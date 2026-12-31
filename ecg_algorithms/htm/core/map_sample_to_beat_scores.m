function beat_scores = map_sample_to_beat_scores(sample_scores, beat_start, beat_end, aggregation_method)
% MAP_SAMPLE_TO_BEAT_SCORES - Map sample anomaly scores to beat-level scores.
% MATLAB R2024b baseline.

if nargin < 4 || isempty(aggregation_method)
    aggregation_method = 'max';
end

sample_scores = double(sample_scores(:));
beat_start = double(beat_start(:));
beat_end = double(beat_end(:));
method = lower(char(string(aggregation_method)));

n_beats = numel(beat_start);
beat_scores = zeros(n_beats, 1);
if n_beats == 0
    return;
end
lengths = beat_end - beat_start + 1;
all_single_sample = all(lengths == 1);
total_points = sum(lengths);

switch method
    case 'mean'
        if all_single_sample
            beat_scores = sample_scores(beat_start);
        else
            csum = [0; cumsum(sample_scores)];
            beat_scores = (csum(beat_end + 1) - csum(beat_start)) ./ lengths;
        end
    case 'max'
        if all_single_sample
            beat_scores = sample_scores(beat_start);
        elseif total_points <= 4e6
            [group_ids, sample_idx] = expand_beat_ranges(beat_start, lengths);
            values = sample_scores(sample_idx);
            beat_scores = accumarray(group_ids, values, [n_beats, 1], @max, 0);
        else
            % Memory-safe fallback for very large records.
            for i = 1:n_beats
                seg = sample_scores(beat_start(i):beat_end(i));
                beat_scores(i) = max(seg);
            end
        end
    case 'p95'
        if all_single_sample
            beat_scores = sample_scores(beat_start);
        elseif total_points <= 2e6
            [group_ids, sample_idx] = expand_beat_ranges(beat_start, lengths);
            values = sample_scores(sample_idx);
            beat_scores = accumarray(group_ids, values, [n_beats, 1], @(x) prctile(x, 95), 0);
        else
            for i = 1:n_beats
                seg = sample_scores(beat_start(i):beat_end(i));
                beat_scores(i) = prctile(seg, 95);
            end
        end
    otherwise
        error('htm_ecg_record_process:BeatMappingFailed', ...
            'Unsupported aggregation_method: %s', method);
end

beat_scores = min(max(beat_scores, 0), 1);
% Stabilize threshold-boundary behavior across backends.
beat_scores = round(beat_scores, 6);
end

function [group_ids, sample_idx] = expand_beat_ranges(beat_start, lengths)
% EXPAND_BEAT_RANGES - Support expand beat ranges within the ECG algorithm implementation.
n_beats = numel(beat_start);
group_ids = repelem((1:n_beats)', lengths);
if isempty(group_ids)
    sample_idx = zeros(0, 1);
    return;
end
offsets = cumsum([0; lengths(1:end-1)]);
rel_idx = (1:sum(lengths)).' - repelem(offsets, lengths);
sample_idx = beat_start(group_ids) + rel_idx - 1;
end
