function [prev_reference_encoding, next_duration, did_reset] = htm_update_delay_duration( ...
        sample_idx, default_encoding, prev_reference_encoding, current_duration, active_bits)
% HTM_UPDATE_DELAY_DURATION - Shared runtime/stage3 delay-reset rule.

SEED_RESET_MAX_INDEX = 2;
OVERLAP_RATIO = 0.7;

overlap_required = double(active_bits) * OVERLAP_RATIO;
if sample_idx <= SEED_RESET_MAX_INDEX || htm_overlap_less_than_threshold( ...
        default_encoding, prev_reference_encoding, overlap_required)
    prev_reference_encoding = default_encoding;
    next_duration = 0;
    did_reset = true;
else
    next_duration = current_duration + 1;
    did_reset = false;
end
end
