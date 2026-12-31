function prep = lead_preprocess_signal(raw_signal, lead_name, fs, bad_sample_policy, beat_start_idx, beat_end_idx)
% LEAD_PREPROCESS_SIGNAL - Lead-aware baseline subtraction preprocessing.
% Reference: ./specs/core/input_spec.md and ./specs/core/error_handling_rules.md.

if nargin < 3
    error('lead_preprocess_signal:InvalidInput', ...
        'raw_signal, lead_name, and fs are required.');
end
if nargin < 4 || isempty(bad_sample_policy)
    bad_sample_policy = 'strict';
end
if nargin == 5
    error('lead_preprocess_signal:MissingBeatBounds', ...
        'beat_start_idx and beat_end_idx must be provided together.');
end
if nargin < 5
    beat_start_idx = [];
    beat_end_idx = [];
end

[baseline_cutoff_hz, high_cutoff_hz] = lead_filter_params(lead_name);
prep = lead_preprocess_with_cutoffs(raw_signal, fs, baseline_cutoff_hz, ...
    high_cutoff_hz, bad_sample_policy, beat_start_idx, beat_end_idx);
prep.lead_name = upper(string(lead_name));
end
