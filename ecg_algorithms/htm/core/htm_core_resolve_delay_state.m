function delay_state = htm_core_resolve_delay_state(cfg, runtime_ctx, encoding_width)
% HTM_CORE_RESOLVE_DELAY_STATE - Resolve optional delay remapping state.

delay_state = struct( ...
    'enabled', false, ...
    'values', [], ...
    'inv_encoding_map', {{1:encoding_width}}, ...
    'map_idx', 0, ...
    'prev_delay_bin_idx', 0);

if ~isfield(runtime_ctx, 'delay_hist') || isempty(runtime_ctx.delay_hist)
    return;
end

delay_values = htm_select_delay_bins_from_hist(double(runtime_ctx.delay_hist(:).'));
if isempty(delay_values)
    return;
end

delay_state.enabled = true;
delay_state.values = delay_values;
delay_state.inv_encoding_map = cell(1, numel(delay_values) + 1);
delay_state.inv_encoding_map{1} = 1:encoding_width;
for i = 1:numel(delay_values)
    stream_id = 65536 + double(delay_values(i));
    perm = htm_generate_deterministic_permutation(encoding_width, cfg.permutation_seed, stream_id);
    inv_perm = zeros(1, encoding_width);
    inv_perm(perm) = 1:encoding_width;
    delay_state.inv_encoding_map{i + 1} = inv_perm;
end
end
