function idx_cells = htm_sparse_matrix_to_index_cells(matrix)
% HTM_SPARSE_MATRIX_TO_INDEX_CELLS - Convert sparse/dense matrix columns to index cells.

num_cols = size(matrix, 2);
idx_cells = cell(1, num_cols);
if num_cols == 0
    return;
end

[row_idx, col_idx] = find(matrix);
if isempty(row_idx)
    idx_cells(:) = {[]};
    return;
end

split_idx = [1; find(diff(col_idx)) + 1; numel(col_idx) + 1];
for s = 1:(numel(split_idx) - 1)
    i0 = split_idx(s);
    i1 = split_idx(s + 1) - 1;
    idx_cells{col_idx(i0)} = row_idx(i0:i1);
end

for c = 1:num_cols
    if isempty(idx_cells{c})
        idx_cells{c} = [];
    end
end
end
