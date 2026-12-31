function delay_bins = htm_select_delay_bins_from_hist(delay_hist)
% HTM_SELECT_DELAY_BINS_FROM_HIST - Select active delay bins from stage-3 histogram.
base_bins = htm_delay_bins_default();
delay_bins = [];
for idx = 1:numel(delay_hist)
    bin_val = delay_hist(end - idx + 1);
    if bin_val ~= 0
        i1 = numel(base_bins) - idx + 2;
        i2 = numel(base_bins) - idx + 3;
        if i1 >= 1 && i1 <= numel(base_bins) && i2 >= 1 && i2 <= numel(base_bins)
            delay_bins = [base_bins(i1), base_bins(i2)];
        end
        return;
    end
end
end
