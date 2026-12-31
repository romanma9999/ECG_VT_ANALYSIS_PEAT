function normalization_params = htm_beat_segment_resolve_lead_normalization_params( ...
        filtered_signal, beat_start_idx, beat_end_idx, htm_cfg)
% HTM_BEAT_SEGMENT_RESOLVE_LEAD_NORMALIZATION_PARAMS - Compute beat-segment HTM lead scaling state.
% Reference: ./specs/core/input_spec.md.
% MATLAB R2024b baseline.

scope = char(upper(string(htm_cfg.beat_segment.lead_normalization_scope)));

normalization_params = struct( ...
    'scope', scope, ...
    'lead_min', [], ...
    'lead_max', []);

if strcmp(scope, 'BEAT_LEVEL')
    return;
end

[lead_min, lead_max] = compute_lead_normalization_range( ...
    filtered_signal, beat_start_idx, beat_end_idx, double(htm_cfg.beat_segment.warmup_beats));
normalization_params.lead_min = lead_min;
normalization_params.lead_max = lead_max;
end

function [lead_min, lead_max] = compute_lead_normalization_range( ...
        filtered_signal, beat_start_idx, beat_end_idx, warmup_beats)
% COMPUTE_LEAD_NORMALIZATION_RANGE - Compute one lead-level range before beat encoding.
if isempty(filtered_signal) || ~isnumeric(filtered_signal) || ~isvector(filtered_signal)
    error('htm_beat_segment_resolve_lead_normalization_params:BadFilteredSignal', ...
        'filtered_signal must be a non-empty numeric vector for lead-level normalization.');
end
filtered_signal = double(filtered_signal(:));

if warmup_beats == 0
    [lead_min, lead_max] = whole_lead_range(filtered_signal);
    return;
end

num_warmup = min(warmup_beats, numel(beat_start_idx));
if num_warmup < 1
    [lead_min, lead_max] = whole_lead_range(filtered_signal);
    return;
end

assert_valid_warmup_boundaries(beat_start_idx, beat_end_idx, num_warmup, numel(filtered_signal));
sample_start = double(beat_start_idx(1));
sample_end = double(beat_end_idx(num_warmup));
warmup_span = filtered_signal(sample_start:sample_end);
lead_min = min(warmup_span);
lead_max = max(warmup_span);
end

function [lead_min, lead_max] = whole_lead_range(filtered_signal)
% WHOLE_LEAD_RANGE - Preserve the existing min/max behavior at lead scope.
lead_min = min(filtered_signal);
lead_max = max(filtered_signal);
end

function assert_valid_warmup_boundaries(beat_start_idx, beat_end_idx, num_warmup, signal_length)
% ASSERT_VALID_WARMUP_BOUNDARIES - Guard indexing invariants after schema validation.
if numel(beat_start_idx) ~= numel(beat_end_idx)
    error('htm_beat_segment_resolve_lead_normalization_params:BadWarmupBoundaries', ...
        'beat_start_idx and beat_end_idx must have matching lengths for warmup normalization.');
end

selected_starts = double(beat_start_idx(1:num_warmup));
selected_ends = double(beat_end_idx(1:num_warmup));
if any(~isfinite(selected_starts)) || any(~isfinite(selected_ends)) || ...
        any(selected_starts ~= floor(selected_starts)) || any(selected_ends ~= floor(selected_ends)) || ...
        any(selected_starts < 1) || any(selected_ends > signal_length) || any(selected_ends < selected_starts) || ...
        selected_ends(end) < selected_starts(1)
    error('htm_beat_segment_resolve_lead_normalization_params:BadWarmupBoundaries', ...
        'Warmup beat boundaries must define a finite integer sample span within filtered_signal.');
end
end
