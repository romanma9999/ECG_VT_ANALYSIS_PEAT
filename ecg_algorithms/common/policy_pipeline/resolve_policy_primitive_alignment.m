function [values, mapping, selected_mask] = ...
        resolve_policy_primitive_alignment(detector_result, source, ...
        lead_idx, caller_name)
% RESOLVE_POLICY_PRIMITIVE_ALIGNMENT Resolve beat or time-aligned primitives.
% Reference: ./specs/core/input_spec.md and
% ./specs/core/error_handling_rules.md.
% MATLAB R2024b baseline.

if nargin < 4 || isempty(caller_name)
    caller_name = 'resolve_policy_primitive_alignment';
end
caller_name = char(string(caller_name));
if ~isstruct(detector_result) || ~isscalar(detector_result) || ...
        ~isstruct(source) || ~isscalar(source) || ...
        ~(isnumeric(lead_idx) && isscalar(lead_idx) && ...
        isfinite(lead_idx) && lead_idx == fix(lead_idx) && lead_idx >= 1) || ...
        ~isfield(source, 'values_by_lead') || ...
        ~isfield(source, 'alignment_by_lead') || ...
        lead_idx > numel(source.values_by_lead) || ...
        lead_idx > numel(source.alignment_by_lead)
    error([caller_name ':InvalidAlignmentInput'], ...
        'Detector, score source, and lead index must identify one primitive stream.');
end

raw_values = source.values_by_lead{lead_idx};
alignment = source.alignment_by_lead{lead_idx};
if ~isnumeric(raw_values) || ~isstruct(alignment) || ~isscalar(alignment)
    error([caller_name ':InvalidAlignment'], ...
        'Primitive values must be numeric and alignment must be a scalar struct.');
end
values = double(raw_values(:));

if isfield(alignment, 'primitive_to_beat')
    mapping = double(alignment.primitive_to_beat(:));
    selected_mask = true(size(values));
    validate_mapping(values, mapping, detector_result, caller_name);
    return;
end
if ~isfield(alignment, 'time_sec')
    error([caller_name ':MissingAlignment'], ...
        'Primitive alignment requires primitive_to_beat or time_sec.');
end

times = double(alignment.time_sec(:));
if numel(times) ~= numel(values) || any(~isfinite(times)) || ...
        any(times < 0) || any(diff(times) < 0)
    error([caller_name ':InvalidTimeAlignment'], ...
        'time_sec must be a finite, nonnegative, nondecreasing primitive grid.');
end
required = {'fs', 'beat_start_idx', 'beat_end_idx'};
if ~all(isfield(detector_result, required))
    error([caller_name ':InvalidDetectorBeatGrid'], ...
        'Time alignment requires detector fs and beat boundaries.');
end
fs = double(detector_result.fs);
beat_start = double(detector_result.beat_start_idx(:));
beat_end = double(detector_result.beat_end_idx(:));
if ~(isscalar(fs) && isfinite(fs) && fs > 0) || ...
        isempty(beat_start) || numel(beat_start) ~= numel(beat_end) || ...
        any(beat_start < 1 | beat_end < beat_start) || ...
        any(beat_start ~= fix(beat_start) | beat_end ~= fix(beat_end))
    error([caller_name ':InvalidDetectorBeatGrid'], ...
        'Detector fs and beat boundaries must define a valid sample grid.');
end

max_sample = max(beat_end);
sample_to_beat = zeros(max_sample, 1);
for beat_idx = 1:numel(beat_start)
    indices = beat_start(beat_idx):beat_end(beat_idx);
    if any(sample_to_beat(indices) ~= 0)
        error([caller_name ':OverlappingBeatGrid'], ...
            'Time-aligned primitive reduction requires nonoverlapping beats.');
    end
    sample_to_beat(indices) = beat_idx;
end

sample_positions = round(times * fs) + 1;
within_grid = sample_positions >= 1 & sample_positions <= max_sample;
resolved = zeros(size(sample_positions));
resolved(within_grid) = sample_to_beat(sample_positions(within_grid));
selected_mask = resolved > 0;
if ~any(selected_mask)
    error([caller_name ':NoBeatAlignedPrimitives'], ...
        'No time-aligned primitives fall inside the detector beat grid.');
end
values = values(selected_mask);
mapping = resolved(selected_mask);
validate_mapping(values, mapping, detector_result, caller_name);
end

function validate_mapping(values, mapping, detector_result, caller_name)
beat_count = numel(detector_result.beat_start_idx);
if numel(mapping) ~= numel(values) || any(~isfinite(mapping)) || ...
        any(mapping ~= fix(mapping)) || ...
        any(mapping < 1 | mapping > beat_count)
    error([caller_name ':InvalidAlignment'], ...
        'Primitive alignment must map every selected value to the detector beat grid.');
end
end
