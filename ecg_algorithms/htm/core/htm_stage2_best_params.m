function stage2_result = htm_stage2_best_params(input_data, htm_cfg, stage1_data, runtime_ctx)
% HTM_STAGE2_BEST_PARAMS - Stage 2 parameter search in MATLAB.
% Reuses precomputed value series per window across SDR probes.

if nargin < 4 || isempty(runtime_ctx)
    runtime_ctx = struct();
end

[window_candidates, sdr_candidates] = get_stage2_candidates();

best_window = window_candidates(1);
best_sdr = sdr_candidates(1);
min_score = inf;

training_count = input_data.training_count;
if training_count <= 0
    stage2_result = struct( ...
        'best_window', best_window, ...
        'best_sdr_size', best_sdr, ...
        'min_score', 0);
    return;
end

sum_window = double(htm_cfg.sum_window);
sum_threshold = double(htm_cfg.sum_threshold);
start_idx = min(training_count + 1, floor(training_count * 0.2) + 1);
probe_base_cfg = build_probe_base_cfg(htm_cfg);
enc_cfg_range = htm_resolve_encoder_cfg(input_data, probe_base_cfg, stage1_data);
window_series_cache = containers.Map('KeyType', 'char', 'ValueType', 'any');

stop_search = false;
for sdr = sdr_candidates
    for window = window_candidates
        series_info = get_window_series( ...
            window_series_cache, input_data, probe_base_cfg, enc_cfg_range, training_count, window);
        probe_cfg = probe_base_cfg;
        probe_cfg.sdr_size = sdr;
        probe_cfg.window = window;
        score = htm_stage2_probe_score(input_data, probe_cfg, stage1_data, ...
            series_info, training_count, sum_window, sum_threshold, start_idx, min_score, runtime_ctx);
        if score < min_score
            min_score = score;
            best_window = window;
            best_sdr = sdr;
            if min_score == 0
                stop_search = true;
                break;
            end
        end
    end
    if stop_search
        break;
    end
end

best_window = relax_window_if_needed(best_window, htm_cfg.window_tight);

stage2_result = struct( ...
    'best_window', best_window, ...
    'best_sdr_size', best_sdr, ...
    'min_score', min_score);
end

function [window_candidates, sdr_candidates] = get_stage2_candidates()
% GET_STAGE2_CANDIDATES - Return stage2 candidates used by ECG algorithm processing.
% window_candidates = [1, 3, 5, 8, 13, 21, 34, 55, 89];
window_candidates = [1];
sdr_candidates = [512, 1024, 2048];
end

function probe_base_cfg = build_probe_base_cfg(htm_cfg)
% BUILD_PROBE_BASE_CFG - Build probe base cfg used by ECG algorithm processing.
probe_base_cfg = htm_cfg;
probe_base_cfg.search_best_parameters = false;
probe_base_cfg.cpse_encoder_enabled = false;
probe_base_cfg.verbose = false;
end

function series_info = get_window_series( ...
        window_series_cache, input_data, probe_base_cfg, enc_cfg_range, training_count, window)
% GET_WINDOW_SERIES - Return window series used by ECG algorithm processing.
cache_key = sprintf('w_%d', window);
if isKey(window_series_cache, cache_key)
    series_info = window_series_cache(cache_key);
    return;
end

series_cfg = probe_base_cfg;
series_cfg.window = window;
v1_values = htm_prepare_value_series(input_data.filtered_signal(1:training_count), series_cfg, enc_cfg_range);
series_info = struct( ...
    'v1_values', v1_values(:), ...
    'valid_indices', find(~isnan(v1_values)));
window_series_cache(cache_key) = series_info;
end

function best_window = relax_window_if_needed(best_window, window_tight)
% RELAX_WINDOW_IF_NEEDED - Support relax window if needed within the ECG algorithm implementation.
if window_tight
    return;
end

window_progression = [1, 3, 5, 8, 13, 21];
idx = find(window_progression == best_window, 1, 'first');
if ~isempty(idx) && idx < numel(window_progression)
    best_window = window_progression(idx + 1);
end
end
