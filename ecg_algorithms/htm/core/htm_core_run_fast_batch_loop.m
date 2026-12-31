function [anomaly, anomaly_prob, likelihood_state, pending_batch] = htm_core_run_fast_batch_loop( ...
        valid_indices, base_sparse_idx_cells, ctx, pending_batch, anomaly, anomaly_prob, likelihood_state)
% HTM_CORE_RUN_FAST_BATCH_LOOP - Fast path for batch-only HTM execution.
%
% Algorithm ownership:
%   HTM core loop. Used by htm_run_matlab_core when no replay, delay, CPSE,
%   or diff encoding features are active.
%
% Role in flow:
%   Queues precomputed sparse encodings into pending_batch and flushes to
%   native Temporal Memory through ctx.flush_fn.
%
% Inputs and outputs:
%   valid_indices and base_sparse_idx_cells are aligned sample/encoding
%   arrays. anomaly, anomaly_prob, likelihood_state, and pending_batch are
%   updated and returned.
%
% Algorithmic idea:
%   Keep MATLAB work minimal by batching native TM compute calls, while still
%   respecting train-only and freeze-mode learning flags.
%
% Invariants and side effects:
%   No direct native calls are made here; all side effects occur through ctx
%   callbacks from htm_run_matlab_core.

% Stage 1: Resolve the one training-boundary transition this loop must honor.
freeze_transition_idx = ctx.training_count + 1;
n_valid = numel(valid_indices);

% Stage 2: Queue each valid encoding and flush when the batch reaches capacity.
for p = 1:n_valid
    idx = valid_indices(p);
    val1_sparse_idx = base_sparse_idx_cells{p};
    training_period = idx <= ctx.training_count;
    learn = (~ctx.is_learn_train_only || training_period) && ctx.learn_mask(idx);
    permanent = ctx.is_freeze_during_training && training_period && learn;

    if ctx.is_freeze_end_training && idx == freeze_transition_idx
        [anomaly, anomaly_prob, likelihood_state, pending_batch] = ...
            ctx.flush_fn(pending_batch, anomaly, anomaly_prob, likelihood_state);
        ctx.make_permanent_fn();
    end

    if pending_batch.count >= pending_batch.capacity
        [anomaly, anomaly_prob, likelihood_state, pending_batch] = ...
            ctx.flush_fn(pending_batch, anomaly, anomaly_prob, likelihood_state);
    end
    [pending_batch, should_flush] = ctx.push_fn(pending_batch, idx, learn, permanent, val1_sparse_idx);
    if should_flush
        [anomaly, anomaly_prob, likelihood_state, pending_batch] = ...
            ctx.flush_fn(pending_batch, anomaly, anomaly_prob, likelihood_state);
    end
end
end
