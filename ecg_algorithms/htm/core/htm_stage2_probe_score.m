function score = htm_stage2_probe_score(input_data, probe_cfg, stage1_data, ...
        series_info, training_count, sum_window, sum_threshold, start_idx, cap, runtime_ctx)
% HTM_STAGE2_PROBE_SCORE - Run stage-2 probe and return search score only.

probe_runtime_ctx = struct( ...
    'max_records_to_run', training_count, ...
    'return_minimal', true, ...
    'skip_likelihood', true, ...
    'omit_diagnostics', true, ...
    'precomputed_v1_values', series_info.v1_values, ...
    'precomputed_valid_indices', series_info.valid_indices);
if nargin >= 10 && isstruct(runtime_ctx) && isfield(runtime_ctx, 'native_session') && ...
        ~isempty(runtime_ctx.native_session)
    probe_runtime_ctx.native_session = runtime_ctx.native_session;
end

res = htm_run_matlab_core(input_data, probe_cfg, stage1_data, probe_runtime_ctx);
score = count_continuous_exceedances_capped_from_anomaly( ...
    res.anomaly_score, sum_window, sum_threshold, start_idx, cap);
end

function found = count_continuous_exceedances_capped_from_anomaly(anomaly, sum_window, threshold, start_idx, cap)
% COUNT_CONTINUOUS_EXCEEDANCES_CAPPED_FROM_ANOMALY - Support count continuous exceedances capped from anomaly within the ECG algorithm implementation.
x = double(anomaly(:));
n = numel(x);
window = max(1, round(double(sum_window)));
start_idx = max(1, min(n + 1, round(double(start_idx))));
found = 0;
prev_zero = true;
use_cap = isfinite(cap) && cap >= 0;

running = 0;
for i = 1:n
    running = running + x(i);
    if i > window
        running = running - x(i - window);
    end

    if i < start_idx
        continue;
    end

    if running >= threshold
        if prev_zero
            found = found + 1;
            if use_cap && found > cap
                return;
            end
            prev_zero = false;
        end
    else
        prev_zero = true;
    end
end
end
