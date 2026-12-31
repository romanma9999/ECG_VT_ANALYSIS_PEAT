function [beat_start_idx, beat_end_idx] = compute_ecg_segment_boundaries( ...
        r_idx, n, pre_sec, post_sec, max_stream_lag_sec, fs)
% COMPUTE_ECG_SEGMENT_BOUNDARIES Compute the shared asymmetric ECG beat grid.
% MATLAB R2024b baseline.
%
% For consecutive fiducials r_idx(k) and r_idx(k+1), the continuous internal
% cut is 67% forward from r_idx(k), equivalently 33% backward from
% r_idx(k+1):
%
%   cut = r_idx(k) + 0.67 * (r_idx(k+1) - r_idx(k))
%
% The earlier beat ends at floor(cut), and the following beat starts exactly
% one sample later. This inclusive-index convention gives gap-free,
% non-overlapping coverage between the first start and last end. The first
% start and last end retain the configured fixed pre-R and post-R windows,
% clipped to the signal bounds. The streaming-lag cap applies only to the last
% beat end; it does not alter internal ratio-defined cuts.
%
% Inputs:
%   r_idx              - (1xB) or (Bx1) sorted, unique fiducial indices
%   n                  - scalar signal length in samples
%   pre_sec            - fixed first-beat pre-R window in seconds
%   post_sec           - fixed last-beat post-R window in seconds
%   max_stream_lag_sec - maximum lag for the last beat end in seconds
%   fs                 - scalar sampling frequency in Hz
%
% Outputs:
%   beat_start_idx - (Bx1) inclusive beat-start indices
%   beat_end_idx   - (Bx1) inclusive beat-end indices
%
% See also: compute_segment_boundaries, ecg_lead_calc_beat_idxs

r_idx = r_idx(:)';
beat_count = numel(r_idx);
beat_start = zeros(1, beat_count);
beat_end = zeros(1, beat_count);

beat_start(1) = max(1, r_idx(1) - round(pre_sec * fs));
for beat_idx = 1:(beat_count - 1)
    rr_interval = r_idx(beat_idx + 1) - r_idx(beat_idx);
    cut = r_idx(beat_idx) + 0.67 * rr_interval;
    beat_end(beat_idx) = min(n, floor(cut));
    beat_start(beat_idx + 1) = beat_end(beat_idx) + 1;
end

max_lag_samples = max(1, round(max_stream_lag_sec * fs));
beat_end(beat_count) = min(n, r_idx(beat_count) + round(post_sec * fs));
beat_end(beat_count) = min(beat_end(beat_count), ...
    min(n, r_idx(beat_count) + max_lag_samples));

beat_start_idx = beat_start(:);
beat_end_idx = beat_end(:);
end
