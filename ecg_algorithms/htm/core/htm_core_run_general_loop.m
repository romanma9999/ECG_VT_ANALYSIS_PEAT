function [anomaly, anomaly_prob, likelihood_state, pending_batch] = htm_core_run_general_loop( ...
        valid_indices, base_sparse_idx_cells, cpse_state, delay_state, ctx, ...
        pending_batch, anomaly, anomaly_prob, likelihood_state)
% HTM_CORE_RUN_GENERAL_LOOP - General HTM loop with replay, CPSE, delay, and diff support.
%
% Algorithm ownership:
%   HTM core loop. Used when optional encoding or replay features prevent the
%   simpler batch-only path.
%
% Role in flow:
%   Called by htm_run_matlab_core after native encoder/TM setup. Updates
%   anomaly output vectors in place for valid sample indices.
%
% Inputs and outputs:
%   valid_indices and base_sparse_idx_cells are aligned lists of samples and
%   encoder outputs. cpse_state and delay_state carry optional remapping
%   state. ctx contains function handles to native TM calls and helper logic.
%
% Algorithmic idea:
%   For each valid sample, produce the default encoding, optionally remap it
%   for CPSE/delay/diff behavior, decide whether TM should run, then update
%   anomaly, likelihood, and replay state.
%
% Invariants and side effects:
%   Does not allocate native handles. It may flush pending TM batches through
%   ctx.flush_fn and may call ctx.make_permanent_fn at the freeze transition.
%   Native TM semantics are external to this MATLAB loop.

% Stage 1: Initialize replay and loop state.
replay_state = init_replay_state(ctx.replay_capacity);
freeze_transition_idx = ctx.training_count + 1;

is_first_diff_step = true;
prev_val1_sparse_idx = [];
prev_default_encoding_delay_sparse_idx = [];
current_encoding_duration = 0;
n_valid = numel(valid_indices);

% Stage 2: Iterate over valid encoded samples.
for p = 1:n_valid
    idx = valid_indices(p);
    base_sparse_idx = base_sparse_idx_cells{p};

    % Stage 2a: Build the active encoding for this sample.
    [default_sparse_idx, cpse_state, produced_encoding] = ...
        ctx.compute_default_encoding_fn(cpse_state, base_sparse_idx, ctx.encoding_width, ctx.sdr_sparsity);
    if ~produced_encoding
        continue;
    end

    % Stage 2b: Update delay/diff state and replay buffer before TM compute.
    if delay_state.enabled
        delay_bin_idx = htm_get_delay_bin_idx(delay_state.values, current_encoding_duration);
        if delay_bin_idx ~= delay_state.prev_delay_bin_idx
            delay_state.map_idx = delay_bin_idx;
            delay_state.prev_delay_bin_idx = delay_bin_idx;
        end
    end

    val1_sparse_idx = ctx.remap_encoding_fn(default_sparse_idx, delay_state.inv_encoding_map, delay_state.map_idx);
    replay_state = ctx.push_replay_fn(replay_state, val1_sparse_idx);

    training_period = idx <= ctx.training_count;
    learn = (~ctx.is_learn_train_only || training_period) && ctx.learn_mask(idx);
    permanent = ctx.is_freeze_during_training && training_period && learn;

    % Stage 2c: Honor freeze-at-end-of-training before scoring the transition sample.
    if ctx.is_freeze_end_training && idx == freeze_transition_idx
        if pending_batch.count > 0
            [anomaly, anomaly_prob, likelihood_state, pending_batch] = ...
                ctx.flush_fn(pending_batch, anomaly, anomaly_prob, likelihood_state);
        end
        ctx.make_permanent_fn();
    end

    % Stage 2d: Compute anomaly through batch or replay-capable TM path.
    run_tm = ctx.should_run_tm_fn( ...
        ctx.is_diff_encoding, idx, is_first_diff_step, prev_val1_sparse_idx, val1_sparse_idx);
    if ctx.is_diff_encoding
        if is_first_diff_step
            is_first_diff_step = false;
            prev_default_encoding_delay_sparse_idx = default_sparse_idx;
            prev_val1_sparse_idx = val1_sparse_idx;
        end

        if delay_state.enabled
            [prev_default_encoding_delay_sparse_idx, current_encoding_duration] = ...
                htm_update_delay_duration( ...
                idx, default_sparse_idx, prev_default_encoding_delay_sparse_idx, ...
                current_encoding_duration, ctx.active_bits);
        end
    end

    if run_tm
        if ctx.replay_capacity == 0
            if pending_batch.count >= pending_batch.capacity
                [anomaly, anomaly_prob, likelihood_state, pending_batch] = ...
                    ctx.flush_fn(pending_batch, anomaly, anomaly_prob, likelihood_state);
            end
            [pending_batch, should_flush] = ctx.push_fn(pending_batch, idx, learn, permanent, val1_sparse_idx);
            if should_flush
                [anomaly, anomaly_prob, likelihood_state, pending_batch] = ...
                    ctx.flush_fn(pending_batch, anomaly, anomaly_prob, likelihood_state);
            end
        else
            if ctx.learning_gate_enabled
                anomaly(idx) = ctx.tm_compute_fn(val1_sparse_idx, false, false);
                if learn && compare_anomaly_gate(anomaly(idx), ...
                        ctx.anomaly_update_threshold, ctx.anomaly_update_comparator)
                    ctx.tm_compute_fn(val1_sparse_idx, true, permanent);
                end
            else
                anomaly(idx) = ctx.tm_compute_fn(val1_sparse_idx, learn, permanent);
            end
            if ctx.compute_likelihood
                [anomaly_prob(idx), likelihood_state] = ctx.update_likelihood_fn(likelihood_state, anomaly(idx));
            elseif ctx.collect_anomaly_prob
                anomaly_prob(idx) = 0;
            end

            if anomaly(idx) > 0
                replay_matrix = ctx.replay_matrix_fn(replay_state, ctx.encoding_width);
                ctx.tm_compute_batch_fn(replay_matrix);
            end
        end
    else
        anomaly(idx) = 0;
        if ctx.collect_anomaly_prob
            anomaly_prob(idx) = 0;
        end
    end

    prev_val1_sparse_idx = val1_sparse_idx;
end
end

function replay_state = init_replay_state(capacity)
% INIT_REPLAY_STATE - Initialize replay state for ECG algorithm processing.
replay_state = struct( ...
    'capacity', max(0, round(double(capacity))), ...
    'count', 0, ...
    'next_idx', 1, ...
    'column_sparse_idx', {cell(max(1, max(0, round(double(capacity)))), 1)});
end

function tf = compare_anomaly_gate(value, threshold, comparator)
% COMPARE_ANOMALY_GATE - Apply dynamic score-before-learn threshold.
switch char(string(comparator))
    case '<'
        tf = value < threshold;
    case '<='
        tf = value <= threshold;
    case '>'
        tf = value > threshold;
    case '>='
        tf = value >= threshold;
    otherwise
        error('htm_ecg_record_process:BadLearningGateComparator', ...
            'learning gate comparator must be one of: <, <=, >, >=.');
end
end
