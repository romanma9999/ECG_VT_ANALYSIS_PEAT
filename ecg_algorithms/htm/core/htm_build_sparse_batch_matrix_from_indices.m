function matrix = htm_build_sparse_batch_matrix_from_indices(idx_cells, column_count)
% HTM_BUILD_SPARSE_BATCH_MATRIX_FROM_INDICES - Build sparse [column_count x N] active-column matrix.
if isempty(idx_cells)
    matrix = sparse(column_count, 0);
    return;
end

num_cols = numel(idx_cells);
nnz_total = 0;
for c = 1:num_cols
    nnz_total = nnz_total + numel(idx_cells{c});
end

rows = zeros(nnz_total, 1);
cols = zeros(nnz_total, 1);
pos = 1;
for c = 1:num_cols
    idx = idx_cells{c};
    n = numel(idx);
    if n == 0
        continue;
    end
    k = pos:(pos + n - 1);
    rows(k) = idx(:);
    cols(k) = c;
    pos = pos + n;
end

if nnz_total == 0
    matrix = sparse(column_count, num_cols);
else
    matrix = sparse(rows, cols, true, column_count, num_cols, nnz_total);
end
end
