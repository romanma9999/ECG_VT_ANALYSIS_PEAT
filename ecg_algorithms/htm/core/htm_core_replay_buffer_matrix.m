function matrix = htm_core_replay_buffer_matrix(replay, fallback_width)
% HTM_CORE_REPLAY_BUFFER_MATRIX - Build sparse batch matrix from replay ring.

if replay.capacity <= 0 || replay.count <= 0
    matrix = htm_build_sparse_batch_matrix_from_indices({}, fallback_width);
    return;
end
if replay.count < replay.capacity
    cols = replay.column_sparse_idx(1:replay.count);
else
    oldest = replay.next_idx;
    order = [oldest:replay.capacity, 1:oldest-1];
    cols = replay.column_sparse_idx(order);
end
matrix = htm_build_sparse_batch_matrix_from_indices(cols, fallback_width);
end
