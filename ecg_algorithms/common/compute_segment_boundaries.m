function [beat_start_idx, beat_end_idx] = compute_segment_boundaries(r_idx, n, pre_sec, post_sec, max_stream_lag_sec, fs)
% COMPUTE_SEGMENT_BOUNDARIES Compute PLETH/RESP segments from peak indices.
% MATLAB R2024b baseline.
%
% Used by pleth_lead_calc_beat_idxs and resp_lead_calc_beat_idxs. Internal
% boundaries use Voronoi midpoints with a streaming-lag cap. ECG segmentation
% uses compute_ecg_segment_boundaries and its asymmetric 33%/67% RR split.
%
% Inputs:
%   r_idx              - (1×B) or (B×1) integer peak indices (sorted, unique)
%   n                  - scalar, total signal length (samples)
%   pre_sec            - scalar, pre-peak window in seconds (for first beat only)
%   post_sec           - scalar, post-peak window in seconds (for last beat only)
%   max_stream_lag_sec - scalar, maximum streaming lag in seconds
%   fs                 - scalar, sampling frequency (Hz)
%
% Outputs:
%   beat_start_idx - (B×1) integer beat start indices (inclusive)
%   beat_end_idx   - (B×1) integer beat end indices (inclusive)
%
% Algorithm:
%   1. Left boundaries: first beat uses pre_sec window; others use Voronoi midpoints
%   2. Right boundaries: last beat uses post_sec window; others use Voronoi midpoints
%   3. Streaming lag cap: R(k) ≤ r_idx(k) + max_lag_samp
%   4. Exclusivity: L(k) ≥ R(k-1) + 1
%
% See also: compute_ecg_segment_boundaries, pleth_lead_calc_beat_idxs,
% resp_lead_calc_beat_idxs

    r_idx = r_idx(:)'; % ensure row vector for indexing
    max_lag_samp = max(1, round(max_stream_lag_sec * fs));

    B = numel(r_idx);
    L = zeros(1, B);
    R = zeros(1, B);

    % Left boundaries
    L(1) = max(1, r_idx(1) - round(pre_sec * fs));
    for k = 2:B
        mid = floor((r_idx(k-1) + r_idx(k)) / 2);
        L(k) = max(1, mid + 1);
    end

    % Right boundaries
    for k = 1:B-1
        mid = floor((r_idx(k) + r_idx(k+1)) / 2);
        R(k) = min(n, mid);
    end
    R(B) = min(n, r_idx(B) + round(post_sec * fs));

    % Enforce streaming lag and exclusivity
    for k = 1:B
        R(k) = min(R(k), min(n, r_idx(k) + max_lag_samp));
        if k < B
            L(k+1) = max(L(k+1), min(n, r_idx(k) + 1));
        end
        if k > 1
            L(k) = max(L(k), R(k-1) + 1);
        end
        if R(k) < L(k), R(k) = L(k); end
    end
    R(B) = min(R(B), min(n, r_idx(B) + max_lag_samp));

    % Output as column vectors
    beat_start_idx = L(:);
    beat_end_idx   = R(:);
end
