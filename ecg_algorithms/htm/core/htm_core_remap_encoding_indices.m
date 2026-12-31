function mapped = htm_core_remap_encoding_indices(sparse_idx, inv_encoding_map, map_idx_zero)
% HTM_CORE_REMAP_ENCODING_INDICES - Remap sparse indices by selected delay permutation.

if isempty(sparse_idx) || map_idx_zero <= 0 || numel(inv_encoding_map) <= 1
    mapped = sparse_idx(:);
    return;
end
map_idx = map_idx_zero + 1;
if map_idx > numel(inv_encoding_map)
    mapped = sparse_idx(:);
    return;
end
inv_perm = inv_encoding_map{map_idx};
mapped = inv_perm(sparse_idx(:));
mapped = mapped(:);
end
