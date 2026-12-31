function tf = htm_core_should_run_tm(is_diff_encoding, idx, is_first_step, prev_encoding, curr_encoding)
% HTM_CORE_SHOULD_RUN_TM - Decide if TM should run for this timestep.

if ~is_diff_encoding
    tf = true;
    return;
end
if is_first_step || isempty(prev_encoding)
    tf = true;
    return;
end
if idx <= 1
    tf = true;
    return;
end
tf = ~isequal(prev_encoding, curr_encoding);
end
