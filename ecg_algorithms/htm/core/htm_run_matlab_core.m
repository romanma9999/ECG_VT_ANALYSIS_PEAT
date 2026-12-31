function result = htm_run_matlab_core(input_data, htm_cfg, stage1_data, runtime_ctx)
% HTM_RUN_MATLAB_CORE - MATLAB-owned HTM execution loop using the native bridge.
%
% Algorithm ownership:
%   HTM core. This is the dense per-sample execution coordinator below
%   run_htm_matlab_backend.
%
% Role in flow:
%   Creates native encoder and Temporal Memory objects, prepares sparse
%   encodings, chooses a fast or general loop, and materializes the legacy
%   runner-shaped output.
%
% Inputs and outputs:
%   input_data contains raw_signal, filtered_signal, attack labels, and
%   training_count. htm_cfg is normalized runtime configuration. stage1_data
%   contains profile information. runtime_ctx carries overrides such as the
%   native session or precomputed values. result includes anomaly_score and,
%   when non-minimal, prediction_5, anomaly_likelihood, attack_label, and
%   diagnostics.
%
% Algorithmic idea:
%   Encode valid filtered-signal values through the native encoder, feed
%   sparse indices to Temporal Memory in batches where possible, optionally
%   compute anomaly likelihood, and defer complex replay/delay/CPSE behavior
%   to the general loop.
%
% Invariants and side effects:
%   Native encoder/TM handles are destroyed through onCleanup. Output vector
%   lengths stay aligned to runtime.max_records_to_run. Native HTM bridge
%   behavior is external. Reference: ./specs/core/input_spec.md.

LIKELIHOOD_PERIOD = 1000;
if nargin < 4
    runtime_ctx = [];
end
% Stage 1: Resolve runtime options and native session.
runtime = htm_resolve_runtime_options(runtime_ctx, numel(input_data.filtered_signal));
native_session = htm_get_runtime_native_session(runtime.native_session_override, htm_cfg);

% --- Runtime Mode Flags ---
max_records_to_run = runtime.max_records_to_run;
return_minimal = runtime.return_minimal;
compute_likelihood = runtime.compute_likelihood;
collect_anomaly_prob = runtime.collect_anomaly_prob;
emit_diagnostics = runtime.emit_diagnostics;

anomaly = zeros(max_records_to_run, 1);
if collect_anomaly_prob
    anomaly_prob = zeros(max_records_to_run, 1);
else
    anomaly_prob = [];
end

% --- Native Object Setup ---
enc_handle = [];
tm_handle = [];
cleanup_state = containers.Map('KeyType', 'char', 'ValueType', 'any');
cleanup_state('enc') = [];
cleanup_state('tm') = [];
cleanup_obj = onCleanup(@() cleanup_bridge_handles(native_session, cleanup_state('enc'), cleanup_state('tm'))); %#ok<NASGU>

enc_cfg = htm_resolve_encoder_cfg(input_data, htm_cfg, stage1_data);
enc_info = htm_native_call(native_session, 'encoder_create', enc_cfg.bridge_cfg);
enc_handle = enc_info.handle;
cleanup_state('enc') = enc_handle;
encoding_width = double(enc_info.width);

tm_cfg = htm_build_tm_cfg(encoding_width, htm_cfg);
tm_info = htm_native_call(native_session, 'tm_create', tm_cfg);
tm_handle = tm_info.handle;
cleanup_state('tm') = tm_handle;

% Stage 2: Resolve learning/freezing modes and optional temporal state.
is_diff_encoding = strcmpi(htm_cfg.encoding_type, 'diff');
is_learn_train_only = strcmpi(htm_cfg.learn_type, 'train_only');
is_freeze_during_training = strcmpi(htm_cfg.freeze_type, 'during_training');
is_freeze_end_training = strcmpi(htm_cfg.freeze_type, 'end_training');
learning_gate_ctx = resolve_learning_gate_core_ctx(input_data, htm_cfg, max_records_to_run);
replay_capacity = max(0, round(double(htm_cfg.replay_buffer)));
batch_enabled = replay_capacity == 0;
batch_flush_size = max(1, round(double(htm_cfg.tm_batch_flush_size)));
pending_batch = init_tm_batch(batch_flush_size, encoding_width);

% --- Optional Encoding/Delay State ---
cpse_state = htm_core_resolve_cpse_state(htm_cfg, encoding_width);
delay_state = htm_core_resolve_delay_state(htm_cfg, runtime_ctx, encoding_width);

if compute_likelihood
    likelihood_state = htm_init_anomaly_likelihood(LIKELIHOOD_PERIOD);
else
    likelihood_state = struct();
end

attack_label = [];
if ~return_minimal && input_data.training_count < max_records_to_run
    attack_label = double(input_data.attack_label_full(input_data.training_count + 1:max_records_to_run));
end

[v1_values, valid_indices] = resolve_v1_series(input_data, htm_cfg, enc_cfg, runtime, max_records_to_run);
if ~isempty(valid_indices)
    base_sparse_idx_cells = htm_encode_many_to_index_cells( ...
        native_session, enc_handle, v1_values(valid_indices));
else
    base_sparse_idx_cells = cell(1, 0);
end

can_use_fast_loop = batch_enabled && ~cpse_state.enabled && ~delay_state.enabled && ...
    replay_capacity == 0 && ~is_diff_encoding;

% Stage 3: Choose the fast batch loop unless optional features require the general loop.
if can_use_fast_loop
    fast_ctx = struct( ...
        'training_count', input_data.training_count, ...
        'is_learn_train_only', is_learn_train_only, ...
        'is_freeze_during_training', is_freeze_during_training, ...
        'is_freeze_end_training', is_freeze_end_training, ...
        'learn_mask', learning_gate_ctx.learn_mask, ...
        'push_fn', @push_tm_batch, ...
        'flush_fn', @(pending, a, ap, ls) htm_core_flush_tm_batch(native_session, tm_handle, pending, a, ap, ls, compute_likelihood, learning_gate_ctx), ...
        'make_permanent_fn', @() htm_native_call(native_session, 'tm_make_permanent', tm_handle));

    [anomaly, anomaly_prob, likelihood_state, pending_batch] = htm_core_run_fast_batch_loop( ...
        valid_indices, base_sparse_idx_cells, fast_ctx, pending_batch, anomaly, anomaly_prob, likelihood_state);
else
    general_ctx = struct( ...
        'training_count', input_data.training_count, ...
        'is_diff_encoding', is_diff_encoding, ...
        'is_learn_train_only', is_learn_train_only, ...
        'is_freeze_during_training', is_freeze_during_training, ...
        'is_freeze_end_training', is_freeze_end_training, ...
        'learn_mask', learning_gate_ctx.learn_mask, ...
        'learning_gate_enabled', learning_gate_ctx.enabled, ...
        'anomaly_update_threshold', learning_gate_ctx.anomaly_update_threshold, ...
        'anomaly_update_comparator', learning_gate_ctx.anomaly_update_comparator, ...
        'replay_capacity', replay_capacity, ...
        'encoding_width', encoding_width, ...
        'active_bits', enc_cfg.active_bits, ...
        'sdr_sparsity', htm_cfg.sdr_sparsity, ...
        'compute_likelihood', compute_likelihood, ...
        'collect_anomaly_prob', collect_anomaly_prob, ...
        'push_fn', @push_tm_batch, ...
        'flush_fn', @(pending, a, ap, ls) htm_core_flush_tm_batch(native_session, tm_handle, pending, a, ap, ls, compute_likelihood, learning_gate_ctx), ...
        'make_permanent_fn', @() htm_native_call(native_session, 'tm_make_permanent', tm_handle), ...
        'remap_encoding_fn', @htm_core_remap_encoding_indices, ...
        'should_run_tm_fn', @htm_core_should_run_tm, ...
        'compute_default_encoding_fn', @htm_core_compute_default_encoding, ...
        'push_replay_fn', @htm_core_replay_buffer_push, ...
        'replay_matrix_fn', @htm_core_replay_buffer_matrix, ...
        'tm_compute_fn', @(val, learn, permanent) double(htm_native_call(native_session, 'tm_compute', tm_handle, val, learn, permanent)), ...
        'tm_compute_batch_fn', @(mx) htm_native_call(native_session, 'tm_compute_batch', tm_handle, mx, false, false), ...
        'update_likelihood_fn', @htm_update_anomaly_likelihood);

    [anomaly, anomaly_prob, likelihood_state, pending_batch] = htm_core_run_general_loop( ...
        valid_indices, base_sparse_idx_cells, cpse_state, delay_state, general_ctx, ...
        pending_batch, anomaly, anomaly_prob, likelihood_state);
end

% Stage 4: Flush any remaining batched TM work.
if batch_enabled
    [anomaly, anomaly_prob, likelihood_state, pending_batch] = ...
        htm_core_flush_tm_batch(native_session, tm_handle, pending_batch, anomaly, anomaly_prob, likelihood_state, compute_likelihood, learning_gate_ctx); %#ok<ASGLU>
end

% Stage 5: Materialize minimal or legacy-compatible output.
if return_minimal
    if emit_diagnostics
        diagnostics = htm_core_build_diagnostics(htm_cfg, delay_state, max_records_to_run);
    else
        diagnostics = '';
    end
    result = struct( ...
        'anomaly_score', anomaly, ...
        'diagnostics', diagnostics);
    return;
end

prediction_5 = anomaly;
if ~collect_anomaly_prob
    anomaly_prob = zeros(max_records_to_run, 1);
end
result = struct( ...
    'raw_input', input_data.raw_signal(1:max_records_to_run), ...
    'filtered_input', input_data.filtered_signal(1:max_records_to_run), ...
    'prediction_5', prediction_5, ...
    'anomaly_score', anomaly, ...
    'anomaly_likelihood', anomaly_prob, ...
    'attack_label', attack_label(:), ...
    'test_count', numel(attack_label), ...
    'used_sdr_size', double(htm_cfg.sdr_size), ...
    'used_window', double(htm_cfg.window), ...
    'diagnostics', htm_core_build_diagnostics(htm_cfg, delay_state, max_records_to_run));
end

function [v1_values, valid_indices] = resolve_v1_series(input_data, htm_cfg, enc_cfg, runtime, max_records_to_run)
% RESOLVE_V1_SERIES - Resolve v1 series for the active algorithm path.
if ~isempty(runtime.precomputed_v1_values)
    v1_values = runtime.precomputed_v1_values;
    if numel(v1_values) < max_records_to_run
        error('htm_ecg_record_process:HTMExecutionFailed', ...
            'runtime_ctx.precomputed_v1_values is shorter than max_records_to_run.');
    end
    v1_values = v1_values(1:max_records_to_run);
    if ~isempty(runtime.precomputed_valid_indices)
        valid_indices = runtime.precomputed_valid_indices;
        valid_indices = valid_indices(valid_indices >= 1 & valid_indices <= max_records_to_run);
    else
        valid_indices = find(~isnan(v1_values));
    end
    return;
end

v1_values = htm_prepare_value_series(input_data.filtered_signal(1:max_records_to_run), htm_cfg, enc_cfg);
valid_indices = find(~isnan(v1_values));
end

function learning_gate_ctx = resolve_learning_gate_core_ctx(input_data, htm_cfg, max_records_to_run)
% RESOLVE_LEARNING_GATE_CORE_CTX - Resolve sample mask and dynamic gate config.
gate_cfg = htm_cfg.learning_gate;
if isfield(input_data, 'learn_mask') && ~isempty(input_data.learn_mask)
    learn_mask = logical(input_data.learn_mask(:));
    if numel(learn_mask) < max_records_to_run
        error('htm_ecg_record_process:HTMInvalidRuntimeInput', ...
            'HTM runtime input learn_mask is shorter than max_records_to_run.');
    end
    learn_mask = learn_mask(1:max_records_to_run);
else
    learn_mask = true(max_records_to_run, 1);
end

learning_gate_ctx = struct( ...
    'enabled', logical(gate_cfg.enabled), ...
    'learn_mask', learn_mask(:), ...
    'anomaly_update_threshold', double(gate_cfg.anomaly_update_threshold), ...
    'anomaly_update_comparator', char(string(gate_cfg.anomaly_update_comparator)));
end

function pending = init_tm_batch(capacity, column_count)
% INIT_TM_BATCH - Initialize tm batch for ECG algorithm processing.
if nargin < 1 || isempty(capacity)
    capacity = 4096;
end
if nargin < 2 || isempty(column_count)
    column_count = 0;
end
capacity = max(1, round(double(capacity)));
pending = struct( ...
    'samples', zeros(capacity, 1), ...
    'learn', false(capacity, 1), ...
    'permanent', false(capacity, 1), ...
    'column_sparse_idx', {cell(capacity, 1)}, ...
    'column_count', max(0, round(double(column_count))), ...
    'count', 0, ...
    'capacity', capacity);
end

function [pending, should_flush] = push_tm_batch(pending, sample_idx, learn, permanent, column_sparse_idx)
% PUSH_TM_BATCH - Support push tm batch within the ECG algorithm implementation.
next = pending.count + 1;
pending.samples(next) = sample_idx;
pending.learn(next) = learn;
pending.permanent(next) = permanent;
pending.column_sparse_idx{next} = column_sparse_idx(:);
pending.count = next;
should_flush = next >= pending.capacity;
end

function cleanup_bridge_handles(cfg, enc_handle, tm_handle)
% CLEANUP_BRIDGE_HANDLES - Support cleanup bridge handles within the ECG algorithm implementation.
try
    if ~isempty(tm_handle)
        htm_native_call(cfg, 'tm_destroy', tm_handle);
    end
catch
end
try
    if ~isempty(enc_handle)
        htm_native_call(cfg, 'encoder_destroy', enc_handle);
    end
catch
end
end
