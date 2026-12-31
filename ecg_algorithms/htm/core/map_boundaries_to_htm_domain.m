function [map_start, map_end] = map_boundaries_to_htm_domain(beat_start, beat_end, n_samples, sampling)
% MAP_BOUNDARIES_TO_HTM_DOMAIN - Convert record-domain beat bounds to HTM sample domain.
sampling = max(1, double(sampling));
map_start = floor((double(beat_start(:)) - 1) ./ sampling) + 1;
map_end = floor((double(beat_end(:)) - 1) ./ sampling) + 1;
map_start = max(1, min(n_samples, map_start));
map_end = max(1, min(n_samples, map_end));
end
