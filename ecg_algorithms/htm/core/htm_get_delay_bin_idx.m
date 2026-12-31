function idx = htm_get_delay_bin_idx(bins, value)
% HTM_GET_DELAY_BIN_IDX - Return delay-bin index in [0..numel(bins)].
idx = find(value < bins, 1, 'first') - 1;
if isempty(idx)
    idx = numel(bins);
end
end
