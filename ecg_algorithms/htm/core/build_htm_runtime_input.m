function input_data = build_htm_runtime_input( ...
        signal_vec, Fs, channel_name, training_endpoint_raw, htm_cfg, beat_start_raw, beat_end_raw)
% BUILD_HTM_RUNTIME_INPUT - Build normalized HTM runtime input from in-memory values.
% Reference: ./specs/core/input_spec.md

if nargin < 5
    error('build_htm_runtime_input:InvalidInput', ...
        'training_endpoint_raw and htm_cfg are required.');
end
if nargin < 6
    beat_start_raw = [];
    beat_end_raw = [];
end
if ~(isscalar(training_endpoint_raw) && isnumeric(training_endpoint_raw) && isfinite(training_endpoint_raw))
    error('build_htm_runtime_input:BadTrainingEndpoint', ...
        'training_endpoint_raw must be a finite numeric scalar.');
end

% Trusted pipeline entry: run_ecg_analysis.m validates the HTM context upstream.
raw_signal_full = double(signal_vec(:));
[beat_start_raw, beat_end_raw, has_beat_bounds] = normalize_optional_beat_bounds( ...
    beat_start_raw, beat_end_raw, numel(raw_signal_full));
preprocessing = build_empty_preprocessing_summary(channel_name, Fs);
if isempty(raw_signal_full)
    filtered_signal_full = raw_signal_full;
elseif has_beat_bounds
    prep = lead_preprocess_signal(raw_signal_full, channel_name, Fs, ...
        'strict', beat_start_raw, beat_end_raw);
    filtered_signal_full = prep.filtered_signal;
    preprocessing = build_preprocessing_summary(prep);
else
    prep = lead_preprocess_signal(raw_signal_full, channel_name, Fs);
    filtered_signal_full = prep.filtered_signal;
    preprocessing = build_preprocessing_summary(prep);
end

attack_label_full = zeros(numel(raw_signal_full), 1);
if isempty(raw_signal_full)
    feature_min = 0;
    feature_max = 1;
else
    feature_min = floor(min(raw_signal_full));
    feature_max = ceil(max(raw_signal_full));
    if feature_max <= feature_min
        feature_max = feature_min + 1;
    end
end

sampling = max(1, round(double(htm_cfg.sampling)));
sample_idx = 1:sampling:numel(raw_signal_full);
raw_signal = raw_signal_full(sample_idx);
filtered_signal = filtered_signal_full(sample_idx);
attack_label = attack_label_full(sample_idx);
[beat_start_idx, beat_end_idx] = map_optional_beat_bounds( ...
    beat_start_raw, beat_end_raw, numel(raw_signal), sampling);

% --- Derive Training Slice ---
if training_endpoint_raw <= 0
    training_count = 0;
else
    training_count = floor((max(1, double(training_endpoint_raw)) - 1) / sampling) + 1;
end
training_count = min(training_count, numel(raw_signal));
lowcut = preprocessing.baseline_cutoff_hz;
highcut = preprocessing.high_cutoff_hz;

% --- Output Contract ---
input_data = struct( ...
    'raw_signal', raw_signal(:), ...
    'filtered_signal', filtered_signal(:), ...
    'attack_label_full', attack_label(:), ...
    'training_count', training_count, ...
    'fs', Fs, ...
    'feature_name', channel_name, ...
    'feature_min', feature_min, ...
    'feature_max', feature_max, ...
    'lowcut', double(lowcut), ...
    'highcut', double(highcut), ...
    'sampling', sampling, ...
    'beat_start_idx', beat_start_idx(:), ...
    'beat_end_idx', beat_end_idx(:), ...
    'beat_start_idx_raw', beat_start_raw(:), ...
    'beat_end_idx_raw', beat_end_raw(:), ...
    'preprocessing', preprocessing);
end

function [beat_start_raw, beat_end_raw, has_beat_bounds] = normalize_optional_beat_bounds( ...
        beat_start_raw, beat_end_raw, signal_len)
% NORMALIZE_OPTIONAL_BEAT_BOUNDS - Validate optional raw-domain beat mapping.
has_beat_bounds = ~(isempty(beat_start_raw) && isempty(beat_end_raw));
if ~has_beat_bounds
    beat_start_raw = zeros(0, 1);
    beat_end_raw = zeros(0, 1);
    return;
end

beat_start_raw = double(beat_start_raw(:));
beat_end_raw = double(beat_end_raw(:));
if numel(beat_start_raw) ~= numel(beat_end_raw)
    error('build_htm_runtime_input:BadBeatBounds', ...
        'beat_start_raw and beat_end_raw must have matching sizes.');
end
if isempty(beat_start_raw)
    return;
end
if signal_len <= 0 || any(~isfinite(beat_start_raw)) || any(~isfinite(beat_end_raw)) || ...
        any(floor(beat_start_raw) ~= beat_start_raw) || ...
        any(floor(beat_end_raw) ~= beat_end_raw) || ...
        any(beat_start_raw < 1 | beat_end_raw < beat_start_raw | beat_end_raw > signal_len) || ...
        any(beat_start_raw(2:end) < beat_end_raw(1:end-1))
    error('build_htm_runtime_input:BadBeatBounds', ...
        'HTM runtime beat bounds must be finite, ordered, non-overlapping, and within signal bounds.');
end
end

function [beat_start_idx, beat_end_idx] = map_optional_beat_bounds( ...
        beat_start_raw, beat_end_raw, sample_count, sampling)
% MAP_OPTIONAL_BEAT_BOUNDS - Convert raw-domain beats to sampled HTM domain.
if isempty(beat_start_raw)
    beat_start_idx = zeros(0, 1);
    beat_end_idx = zeros(0, 1);
    return;
end

sampling = max(1, double(sampling));
beat_start_idx = floor((double(beat_start_raw(:)) - 1) ./ sampling) + 1;
beat_end_idx = floor((double(beat_end_raw(:)) - 1) ./ sampling) + 1;
beat_start_idx = max(1, min(sample_count, beat_start_idx));
beat_end_idx = max(1, min(sample_count, beat_end_idx));
end

function preprocessing = build_preprocessing_summary(prep)
% BUILD_PREPROCESSING_SUMMARY - Keep compact preprocessing evidence in input.
preprocessing = struct( ...
    'baseline_cutoff_hz', double(prep.baseline_cutoff_hz), ...
    'high_cutoff_hz', double(prep.high_cutoff_hz), ...
    'nyquist_hz', double(prep.nyquist_hz), ...
    'filter_order', double(prep.filter_order), ...
    'diagnostics', prep.diagnostics);
end

function preprocessing = build_empty_preprocessing_summary(channel_name, Fs)
% BUILD_EMPTY_PREPROCESSING_SUMMARY - Preserve cutoff metadata for empty input.
[baseline_cutoff_hz, high_cutoff_hz] = lead_filter_params(channel_name);
preprocessing = struct( ...
    'baseline_cutoff_hz', double(baseline_cutoff_hz), ...
    'high_cutoff_hz', double(high_cutoff_hz), ...
    'nyquist_hz', double(Fs) / 2, ...
    'filter_order', 2, ...
    'diagnostics', struct());
end
