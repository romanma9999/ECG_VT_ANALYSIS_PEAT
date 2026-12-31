function out = resample_htm_segment_scores(seg_scores, n_points)
% RESAMPLE_HTM_SEGMENT_SCORES - Resample one HTM score segment to fixed length.

n_points = max(1, round(double(n_points)));
seg_scores = double(seg_scores(:));

if isempty(seg_scores)
    out = zeros(n_points, 1);
    return;
end

if numel(seg_scores) == 1
    out = repmat(seg_scores(1), n_points, 1);
    return;
end

t_src = linspace(0, 1, numel(seg_scores));
t_dst = linspace(0, 1, n_points);
out = interp1(t_src, seg_scores, t_dst, 'pchip', 'extrap').';
end
