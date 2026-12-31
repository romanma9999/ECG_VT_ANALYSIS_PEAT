function replay = htm_core_replay_buffer_push(replay, sparse_idx)
% HTM_CORE_REPLAY_BUFFER_PUSH - Push sparse encoding into replay ring buffer.

if replay.capacity <= 0
    return;
end
replay.column_sparse_idx{replay.next_idx} = sparse_idx(:);
replay.next_idx = replay.next_idx + 1;
if replay.next_idx > replay.capacity
    replay.next_idx = 1;
end
replay.count = min(replay.capacity, replay.count + 1);
end
