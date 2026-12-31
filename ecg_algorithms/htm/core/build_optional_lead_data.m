function lead_data = build_optional_lead_data( ...
    lead_signal, Fs, lead_name, beat_start, beat_end, beat_scores, per_sample_scores, policy_cfg, htm_cfg, plot_ctx, htm_diagnostics)
% BUILD_OPTIONAL_LEAD_DATA - Build optional plotting payload for HTM path.
% Reference: ./specs/core/input_spec.md
% MATLAB R2024b baseline.
if nargin < 11
    htm_diagnostics = struct();
end

raw_signal = double(lead_signal(:));
[filtered_signal, filtered_fs, filtered_beat_start, filtered_beat_end] = ...
    resolve_plot_domain(plot_ctx);

N = double(htm_cfg.lead_data_resample_points);
B = numel(filtered_beat_start);
per_sample_anom = double(per_sample_scores);
if ~isequal(size(per_sample_anom), [N, B])
    error('htm_ecg_record_process:HTMExecutionFailed', ...
        'Expected pre-resampled per-sample anomaly matrix of size [%d x %d].', N, B);
end

[beats_resampled, beat_duration_sec] = resample_filtered_beats( ...
    filtered_signal, filtered_fs, filtered_beat_start, filtered_beat_end, N);
[thr_beat, thr_sample] = resolve_policy_thresholds(policy_cfg);
beat_noise_score = resolve_beat_noise_score(htm_diagnostics, B);

lead_data = struct(...
    'raw_signal', raw_signal, ...
    'filtered_signal', filtered_signal(:), ...
    'fs', filtered_fs, ...
    'beat_start_idx', filtered_beat_start(:), ...
    'beat_end_idx', filtered_beat_end(:), ...
    'beats_resampled', beats_resampled, ...
    'per_beat_anom', beat_scores(:), ...
    'per_sample_anom', min(max(per_sample_anom, 0), 1), ...
    'beat_anomaly_threshold', thr_beat, ...
    'sample_anom_threshold', thr_sample, ...
    'beat_duration_sec', beat_duration_sec(:), ...
    'beat_noise_score', beat_noise_score(:), ...
    'lead_name', upper(string(lead_name)), ...
    'record_sample_step', max(1, round(double(htm_cfg.sampling))), ...
    'htm_diagnostics', htm_diagnostics);
end

function beat_noise_score = resolve_beat_noise_score(htm_diagnostics, B)
% RESOLVE_BEAT_NOISE_SCORE - Reuse HTM gate diagnostics without schema drift.
beat_noise_score = zeros(B, 1);
if isstruct(htm_diagnostics) && isfield(htm_diagnostics, 'beat_noise_score') && ...
        ~isempty(htm_diagnostics.beat_noise_score)
    values = double(htm_diagnostics.beat_noise_score(:));
    if numel(values) ~= B || any(~isfinite(values))
        error('htm_ecg_record_process:HTMExecutionFailed', ...
            'HTM diagnostic beat_noise_score must be a finite B-by-1 vector.');
    end
    beat_noise_score = values;
end
end

function [filtered_signal, filtered_fs, beat_start_idx, beat_end_idx] = ...
        resolve_plot_domain(plot_ctx)
% RESOLVE_PLOT_DOMAIN - Resolve plot domain for the active algorithm path.
filtered_signal = double(plot_ctx.filtered_signal(:));
filtered_fs = double(plot_ctx.filtered_fs);
beat_start_idx = double(plot_ctx.beat_start_idx(:));
beat_end_idx = double(plot_ctx.beat_end_idx(:));

if numel(beat_start_idx) ~= numel(beat_end_idx)
    error('htm_ecg_record_process:HTMExecutionFailed', ...
        'HTM optional lead-data beat indices must have matching sizes.');
end
if ~isscalar(filtered_fs) || ~isfinite(filtered_fs) || filtered_fs <= 0
    error('htm_ecg_record_process:HTMExecutionFailed', ...
        'HTM optional lead-data fs must be a positive scalar.');
end
if any(beat_start_idx < 1 | beat_end_idx < beat_start_idx | beat_end_idx > numel(filtered_signal))
    error('htm_ecg_record_process:HTMExecutionFailed', ...
        'HTM optional lead-data beat indices must lie within filtered_signal bounds.');
end
end

function [beats_resampled, beat_duration_sec] = resample_filtered_beats( ...
        filtered_signal, filtered_fs, beat_start_idx, beat_end_idx, N)
% RESAMPLE_FILTERED_BEATS - Support resample filtered beats within the ECG algorithm implementation.
B = numel(beat_start_idx);
beats_resampled = zeros(N, B);
beat_duration_sec = zeros(B, 1);
opts = struct('normalize_amplitude', false, 'method', 'pchip');

for b = 1:B
    seg = filtered_signal(beat_start_idx(b):beat_end_idx(b));
    [y, dur_sec, ~] = beat_to_fixed_length(seg, filtered_fs, N, opts);
    beats_resampled(:, b) = y(:);
    beat_duration_sec(b) = dur_sec;
end
end

function [thr_beat, thr_sample] = resolve_policy_thresholds(policy_cfg)
% RESOLVE_POLICY_THRESHOLDS - Resolve policy thresholds for the active algorithm path.
thr_beat = double(policy_cfg(1).beat_anomaly_threshold);
thr_sample = double(policy_cfg(1).sample_anomaly_threshold);
end
