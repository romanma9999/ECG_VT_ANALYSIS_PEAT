function [anomaly, anomaly_prob, likelihood_state, pending] = htm_core_flush_tm_batch( ...
        native_session, tm_handle, pending, anomaly, anomaly_prob, likelihood_state, compute_likelihood, learning_gate_ctx)
% HTM_CORE_FLUSH_TM_BATCH - Flush pending TM batch and update HTM outputs.
%
% Algorithm ownership:
%   HTM native bridge integration. Shared by the fast and general core loops.
%
% Role in flow:
%   Converts pending sparse-index batches into a native TM batch call, writes
%   anomaly scores into their sample positions, updates optional anomaly
%   likelihood, and clears the pending batch buffer.
%
% Inputs and outputs:
%   pending contains sample indices, learn/permanent flags, sparse columns,
%   and capacity/count metadata. anomaly/anomaly_prob vectors and
%   likelihood_state are returned after in-place-style updates.
%
% Algorithmic idea:
%   Prefer the newer index-cell bridge command when available; otherwise
%   materialize a sparse batch matrix for the older bridge command.
%
% Invariants and side effects:
%   Sample indices in pending.samples must be valid indices into anomaly.
%   Native bridge command support is cached per runner key. The native bridge
%   remains a black-box dependency.

if nargin < 7 || isempty(compute_likelihood)
    compute_likelihood = true;
end
if nargin < 8 || isempty(learning_gate_ctx)
    learning_gate_ctx = struct('enabled', false);
end
native_session = htm_resolve_native_session(native_session);
if pending.count <= 0
    return;
end

% Stage 1: Extract the active slice of pending samples and compact flags.
use_n = pending.count;
column_sparse_idx = pending.column_sparse_idx(1:use_n);
learn_arg = compress_logical_vector(pending.learn(1:use_n));
permanent_arg = compress_logical_vector(pending.permanent(1:use_n));

% Stage 2: Call native TM batch scoring through the best available bridge command.
if isfield(learning_gate_ctx, 'enabled') && logical(learning_gate_ctx.enabled)
    scores = tm_compute_batch_scores(native_session, tm_handle, column_sparse_idx, ...
        pending.column_count, false, false);
    pending_learn = logical(pending.learn(1:use_n));
    pending_permanent = logical(pending.permanent(1:use_n));
    commit_learn = pending_learn & compare_anomaly_gate( ...
        scores(:), learning_gate_ctx.anomaly_update_threshold, ...
        learning_gate_ctx.anomaly_update_comparator);
    if any(commit_learn)
        tm_compute_batch_scores(native_session, tm_handle, column_sparse_idx(commit_learn), ...
            pending.column_count, compress_logical_vector(true(nnz(commit_learn), 1)), ...
            compress_logical_vector(pending_permanent(commit_learn)));
    end
else
    scores = tm_compute_batch_scores(native_session, tm_handle, column_sparse_idx, ...
        pending.column_count, learn_arg, permanent_arg);
end

% Stage 3: Write scores and likelihoods back into sample-aligned outputs.
sample_idx = pending.samples(1:use_n);
anomaly(sample_idx) = scores(:);
if compute_likelihood
    [batch_prob, likelihood_state] = update_likelihood_batch(likelihood_state, scores(:));
    anomaly_prob(sample_idx) = batch_prob;
elseif ~isempty(anomaly_prob)
    anomaly_prob(sample_idx) = 0;
end

% Stage 4: Clear only the used pending slots for reuse.
pending = reset_tm_batch(pending, use_n);
end

function pending = reset_tm_batch(pending, used_count)
% RESET_TM_BATCH - Support reset tm batch within the ECG algorithm implementation.
if nargin < 2 || isempty(used_count)
    used_count = pending.count;
end
used_count = min(pending.capacity, max(0, round(double(used_count))));
if used_count > 0
    pending.column_sparse_idx(1:used_count) = {[]};
end
pending.count = 0;
end

function scores = tm_compute_batch_scores(native_session, tm_handle, column_sparse_idx, column_count, learn_arg, permanent_arg)
% TM_COMPUTE_BATCH_SCORES - Support tm compute batch scores within the ECG algorithm implementation.
if supports_tm_compute_batch_indices(native_session)
    try
        scores = double(htm_native_call(native_session, 'tm_compute_batch_indices', tm_handle, ...
            column_sparse_idx, learn_arg, permanent_arg));
        return;
    catch ME
        if ~is_unknown_bridge_command_error(ME)
            rethrow(ME);
        end
        supports_tm_compute_batch_indices(native_session, false);
    end
end

batch_matrix = htm_build_sparse_batch_matrix_from_indices(column_sparse_idx, column_count);
scores = double(htm_native_call(native_session, 'tm_compute_batch', tm_handle, batch_matrix, ...
    learn_arg, permanent_arg));
end

function tf = supports_tm_compute_batch_indices(native_session, forced_value)
% SUPPORTS_TM_COMPUTE_BATCH_INDICES - Support supports tm compute batch indices within the ECG algorithm implementation.
persistent support_cache
if isempty(support_cache)
    support_cache = containers.Map('KeyType', 'char', 'ValueType', 'logical');
end

key = bridge_cache_key(native_session);
if nargin >= 2
    support_cache(key) = logical(forced_value);
    tf = support_cache(key);
    return;
end

if isKey(support_cache, key)
    tf = support_cache(key);
    return;
end

tf = false;
try
    info = htm_native_call(native_session, 'bridge_info');
    if isstruct(info) && isfield(info, 'commands')
        tf = any(strcmpi(string(info.commands(:)), "tm_compute_batch_indices"));
    end
catch
    tf = false;
end
support_cache(key) = tf;
end

function key = bridge_cache_key(native_session)
% BRIDGE_CACHE_KEY - Support bridge cache key within the ECG algorithm implementation.
native_session = htm_resolve_native_session(native_session);
key = char(string(native_session.runner_key));
end

function tf = is_unknown_bridge_command_error(ME)
% IS_UNKNOWN_BRIDGE_COMMAND_ERROR - Support is unknown bridge command error within the ECG algorithm implementation.
msg = lower(char(string(ME.message)));
id = lower(char(string(ME.identifier)));
tf = contains(msg, 'unknown bridge command') || contains(msg, 'unknown command') || ...
    contains(id, 'unknowncommand');
end

function [scores, state] = update_likelihood_batch(state, anomaly_values)
% UPDATE_LIKELIHOOD_BATCH - Support update likelihood batch within the ECG algorithm implementation.
anomaly_values = double(anomaly_values(:));
n = numel(anomaly_values);
scores = zeros(n, 1);
for i = 1:n
    anomaly_value = anomaly_values(i);
    if state.stddev > 0
        z = (anomaly_value - state.mean) / state.stddev;
    else
        z = inf;
    end
    likelihood = 1.0 - 0.5 * erfc(z / 1.4142);
    combined = 1.0 - (1.0 - likelihood) * (1.0 - state.prev);
    state.prev = likelihood;

    diff_val = anomaly_value - state.mean;
    incr = state.alpha * diff_val;
    state.mean = state.mean + incr;
    state.var = (1.0 - state.alpha) * (state.var + diff_val * incr);
    state.mean = max(state.mean, 0.03);
    state.var = max(state.var, 0.0003);
    state.stddev = sqrt(state.var);
    state.n_records = state.n_records + 1;

    if state.n_records < state.period
        scores(i) = 0.0;
    else
        scores(i) = log(1.0000000001 - combined) / -23.02585084720009;
    end
end
end

function out = compress_logical_vector(v)
% COMPRESS_LOGICAL_VECTOR - Support compress logical vector within the ECG algorithm implementation.
v = logical(v(:));
if isempty(v)
    out = false;
    return;
end
if all(v == v(1))
    out = v(1);
else
    out = v;
end
end

function tf = compare_anomaly_gate(values, threshold, comparator)
% COMPARE_ANOMALY_GATE - Apply dynamic score-before-learn threshold.
switch char(string(comparator))
    case '<'
        tf = values < threshold;
    case '<='
        tf = values <= threshold;
    case '>'
        tf = values > threshold;
    case '>='
        tf = values >= threshold;
    otherwise
        error('htm_ecg_record_process:BadLearningGateComparator', ...
            'learning gate comparator must be one of: <, <=, >, >=.');
end
end
