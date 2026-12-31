function runtime = htm_resolve_runtime_options(runtime_ctx, n_samples)
% HTM_RESOLVE_RUNTIME_OPTIONS - Normalize optional runtime flags for HTM core execution.
% Reference: ./specs/core/input_spec.md
% MATLAB R2024b baseline.

if nargin < 1 || isempty(runtime_ctx)
    runtime_ctx = struct();
end

runtime = struct( ...
    'max_records_to_run', max(0, round(double(n_samples))), ...
    'return_minimal', false, ...
    'compute_likelihood', true, ...
    'collect_anomaly_prob', true, ...
    'emit_diagnostics', true, ...
    'precomputed_v1_values', [], ...
    'precomputed_valid_indices', [], ...
    'native_session_override', []);

if isfield(runtime_ctx, 'max_records_to_run') && ~isempty(runtime_ctx.max_records_to_run)
    runtime.max_records_to_run = min(runtime.max_records_to_run, round(double(runtime_ctx.max_records_to_run)));
end
runtime.max_records_to_run = max(0, runtime.max_records_to_run);
runtime.return_minimal = has_true_flag(runtime_ctx, 'return_minimal');
runtime.compute_likelihood = ~has_true_flag(runtime_ctx, 'skip_likelihood');
runtime.collect_anomaly_prob = ~(runtime.return_minimal && ~runtime.compute_likelihood);
runtime.emit_diagnostics = ~has_true_flag(runtime_ctx, 'omit_diagnostics');

if isfield(runtime_ctx, 'precomputed_v1_values') && ~isempty(runtime_ctx.precomputed_v1_values)
    runtime.precomputed_v1_values = double(runtime_ctx.precomputed_v1_values(:));
end
if isfield(runtime_ctx, 'precomputed_valid_indices') && ~isempty(runtime_ctx.precomputed_valid_indices)
    runtime.precomputed_valid_indices = double(runtime_ctx.precomputed_valid_indices(:));
end
if isfield(runtime_ctx, 'native_session') && ~isempty(runtime_ctx.native_session)
    runtime.native_session_override = runtime_ctx.native_session;
end
end

function tf = has_true_flag(s, field_name)
% HAS_TRUE_FLAG - Support has true flag within the ECG algorithm implementation.
tf = isfield(s, field_name) && logical(s.(field_name));
end
