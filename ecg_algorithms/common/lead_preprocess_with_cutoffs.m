function prep = lead_preprocess_with_cutoffs(raw_signal, fs, baseline_cutoff_hz, high_cutoff_hz, bad_sample_policy, beat_start_idx, beat_end_idx)
% LEAD_PREPROCESS_WITH_CUTOFFS - Baseline low-pass, subtract, then high low-pass.
% Reference: ./specs/core/input_spec.md and ./specs/core/error_handling_rules.md.

if nargin < 4
    error('lead_preprocess_with_cutoffs:InvalidInput', ...
        'raw_signal, fs, baseline_cutoff_hz, and high_cutoff_hz are required.');
end
if nargin < 5 || isempty(bad_sample_policy)
    bad_sample_policy = 'strict';
end
if nargin == 6
    error('lead_preprocess_with_cutoffs:MissingBeatBounds', ...
        'beat_start_idx and beat_end_idx must be provided together.');
end
if nargin < 6
    beat_start_idx = [];
    beat_end_idx = [];
end

bad_sample_policy = validatestring(bad_sample_policy, {'strict', 'repair'}, ...
    mfilename, 'bad_sample_policy');
fs = validate_sampling_frequency(fs);
[baseline_cutoff_hz, high_cutoff_hz, nyquist_hz] = validate_cutoffs( ...
    baseline_cutoff_hz, high_cutoff_hz, fs);

raw_signal = prepare_signal_samples(raw_signal, bad_sample_policy, ...
    'raw_signal', 'lead_preprocess_with_cutoffs:BadRawSamples');

filter_order = 2;
baseline_estimate = zero_phase_lowpass(raw_signal, fs, baseline_cutoff_hz, ...
    filter_order, 'baseline');
signal_corrected = raw_signal - baseline_estimate;
filtered_signal = zero_phase_lowpass(signal_corrected, fs, high_cutoff_hz, ...
    filter_order, 'scoring');
diagnostics = compute_preprocessing_diagnostics(baseline_estimate, ...
    signal_corrected, fs, beat_start_idx, beat_end_idx);

prep = struct( ...
    'raw_signal', raw_signal, ...
    'filtered_signal', filtered_signal, ...
    'baseline_estimate', baseline_estimate, ...
    'signal_corrected', signal_corrected, ...
    'baseline_cutoff_hz', baseline_cutoff_hz, ...
    'high_cutoff_hz', high_cutoff_hz, ...
    'low_cutoff_hz', baseline_cutoff_hz, ...
    'nyquist_hz', nyquist_hz, ...
    'filter_order', filter_order, ...
    'bad_sample_policy', char(bad_sample_policy), ...
    'diagnostics', diagnostics);
end

function fs = validate_sampling_frequency(fs)
fs = double(fs);
if ~(isscalar(fs) && isfinite(fs) && fs > 0)
    error('lead_preprocess_with_cutoffs:BadFs', ...
        'fs must be a positive scalar.');
end
end

function [baseline_cutoff_hz, high_cutoff_hz, nyquist_hz] = validate_cutoffs( ...
        baseline_cutoff_hz, high_cutoff_hz, fs)
baseline_cutoff_hz = double(baseline_cutoff_hz);
high_cutoff_hz = double(high_cutoff_hz);
nyquist_hz = fs / 2;

if ~(isscalar(baseline_cutoff_hz) && isfinite(baseline_cutoff_hz) && ...
        baseline_cutoff_hz > 0 && baseline_cutoff_hz < nyquist_hz)
    error('lead_preprocess_with_cutoffs:BadBaselineCutoff', ...
        'baseline_cutoff_hz must be a positive scalar below Nyquist.');
end
if ~(isscalar(high_cutoff_hz) && isfinite(high_cutoff_hz) && ...
        high_cutoff_hz > 0 && high_cutoff_hz < nyquist_hz)
    error('lead_preprocess_with_cutoffs:BadHighCutoff', ...
        'high_cutoff_hz must be a positive scalar below Nyquist.');
end
if baseline_cutoff_hz >= high_cutoff_hz
    error('lead_preprocess_with_cutoffs:BadCutoffOrder', ...
        'baseline_cutoff_hz must be smaller than high_cutoff_hz.');
end
end

function y = prepare_signal_samples(x, policy, label, error_id)
% PREPARE_SIGNAL_SAMPLES - Enforce or repair non-finite samples.
y = double(x(:));
if isempty(y) || all(isfinite(y))
    return;
end

if strcmp(policy, 'strict')
    error(error_id, '%s contains non-finite samples.', label);
end

idx = (1:numel(y)).';
finite_mask = isfinite(y);
if any(finite_mask)
    y(~finite_mask) = interp1(idx(finite_mask), y(finite_mask), idx(~finite_mask), ...
        'linear', 'extrap');
    if any(~isfinite(y))
        y(~isfinite(y)) = median(y(isfinite(y)));
    end
else
    y(:) = 0;
end
end

function y = zero_phase_lowpass(x, fs, cutoff_hz, filter_order, stage_name)
[b, a] = butter(filter_order, cutoff_hz / (fs / 2), 'low');
min_samples = 3 * (max(numel(a), numel(b)) - 1);
if numel(x) <= min_samples
    error('lead_preprocess_with_cutoffs:SignalTooShort', ...
        'raw_signal must contain more than %d samples for %s low-pass filtfilt.', ...
        min_samples, stage_name);
end
y = filtfilt(b, a, x);
end

function diagnostics = compute_preprocessing_diagnostics( ...
        baseline_estimate, signal_reference, fs, beat_start_idx, beat_end_idx)
if isempty(beat_start_idx) && isempty(beat_end_idx)
    diagnostics = compute_segment_diagnostics(baseline_estimate, signal_reference, fs);
    diagnostics.is_beat_aligned = false;
    diagnostics.sample_count = numel(baseline_estimate);
    assert_finite_diagnostics(diagnostics);
    return;
end

beat_start_idx = double(beat_start_idx(:));
beat_end_idx = double(beat_end_idx(:));
validate_beat_bounds(beat_start_idx, beat_end_idx, numel(baseline_estimate));

num_beats = numel(beat_start_idx);
diagnostics = empty_beat_diagnostics(num_beats);
for idx = 1:num_beats
    seg = beat_start_idx(idx):beat_end_idx(idx);
    seg_diag = compute_segment_diagnostics( ...
        baseline_estimate(seg), signal_reference(seg), fs);
    diagnostics.baseline_rms(idx, 1) = seg_diag.baseline_rms;
    diagnostics.baseline_peak_to_peak(idx, 1) = seg_diag.baseline_peak_to_peak;
    diagnostics.baseline_slope(idx, 1) = seg_diag.baseline_slope;
    diagnostics.baseline_power(idx, 1) = seg_diag.baseline_power;
    diagnostics.signal_power(idx, 1) = seg_diag.signal_power;
    diagnostics.baseline_power_ratio(idx, 1) = seg_diag.baseline_power_ratio;
    diagnostics.baseline_wander_score(idx, 1) = seg_diag.baseline_wander_score;
    diagnostics.sample_count(idx, 1) = numel(seg);
end
diagnostics.is_beat_aligned = true;
assert_finite_diagnostics(diagnostics);
end

function diagnostics = empty_beat_diagnostics(num_beats)
diagnostics = struct( ...
    'baseline_rms', zeros(num_beats, 1), ...
    'baseline_peak_to_peak', zeros(num_beats, 1), ...
    'baseline_slope', zeros(num_beats, 1), ...
    'baseline_power', zeros(num_beats, 1), ...
    'signal_power', zeros(num_beats, 1), ...
    'baseline_power_ratio', zeros(num_beats, 1), ...
    'baseline_wander_score', zeros(num_beats, 1), ...
    'sample_count', zeros(num_beats, 1), ...
    'is_beat_aligned', true);
end

function diagnostics = compute_segment_diagnostics(baseline_estimate, signal_reference, fs)
baseline_estimate = double(baseline_estimate(:));
signal_reference = double(signal_reference(:));

if isempty(baseline_estimate)
    baseline_rms = 0;
    baseline_peak_to_peak = 0;
    baseline_slope = 0;
    baseline_power = 0;
    signal_power = 0;
else
    baseline_rms = sqrt(mean(baseline_estimate .^ 2));
    baseline_peak_to_peak = max(baseline_estimate) - min(baseline_estimate);
    baseline_slope = estimate_endpoint_slope(baseline_estimate, fs);
    baseline_power = mean(baseline_estimate .^ 2);
    signal_power = mean(signal_reference .^ 2);
end

baseline_power_ratio = safe_power_ratio(baseline_power, signal_power);
diagnostics = struct( ...
    'baseline_rms', baseline_rms, ...
    'baseline_peak_to_peak', baseline_peak_to_peak, ...
    'baseline_slope', baseline_slope, ...
    'baseline_power', baseline_power, ...
    'signal_power', signal_power, ...
    'baseline_power_ratio', baseline_power_ratio, ...
    'baseline_wander_score', baseline_power_ratio);
end

function slope = estimate_endpoint_slope(x, fs)
if numel(x) < 2
    slope = 0;
    return;
end
duration_sec = (numel(x) - 1) / fs;
if duration_sec <= 0
    slope = 0;
else
    slope = (x(end) - x(1)) / duration_sec;
end
end

function ratio = safe_power_ratio(baseline_power, signal_power)
if signal_power <= eps
    if baseline_power <= eps
        ratio = 0;
    else
        ratio = baseline_power / eps;
    end
else
    ratio = baseline_power / signal_power;
end
if ~isfinite(ratio)
    ratio = realmax('double');
end
end

function validate_beat_bounds(beat_start_idx, beat_end_idx, signal_len)
if numel(beat_start_idx) ~= numel(beat_end_idx)
    error('lead_preprocess_with_cutoffs:BadBeatBounds', ...
        'beat_start_idx and beat_end_idx must have matching lengths.');
end
if any(~isfinite(beat_start_idx)) || any(~isfinite(beat_end_idx)) || ...
        any(beat_start_idx ~= floor(beat_start_idx)) || ...
        any(beat_end_idx ~= floor(beat_end_idx)) || ...
        any(beat_start_idx < 1) || any(beat_end_idx < beat_start_idx) || ...
        any(beat_end_idx > signal_len)
    error('lead_preprocess_with_cutoffs:BadBeatBounds', ...
        'beat_start_idx and beat_end_idx must be valid bounds within the signal.');
end
end

function assert_finite_diagnostics(diagnostics)
fields = {'baseline_rms', 'baseline_peak_to_peak', 'baseline_slope', ...
    'baseline_power', 'signal_power', 'baseline_power_ratio', ...
    'baseline_wander_score'};
for idx = 1:numel(fields)
    values = diagnostics.(fields{idx});
    if any(~isfinite(values(:)))
        error('lead_preprocess_with_cutoffs:NonFiniteDiagnostics', ...
            'preprocessing diagnostics must be finite.');
    end
end
end
