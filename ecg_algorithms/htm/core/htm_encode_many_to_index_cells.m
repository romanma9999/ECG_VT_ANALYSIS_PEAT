function idx_cells = htm_encode_many_to_index_cells(native_session, enc_handle, values)
% HTM_ENCODE_MANY_TO_INDEX_CELLS - Encode a numeric batch to sparse-index cells.
% Reference: ./specs/core/input_spec.md
% MATLAB R2024b baseline.

native_session = htm_resolve_native_session(native_session);
values = double(values(:));
if isempty(values)
    idx_cells = cell(1, 0);
    return;
end

if supports_encoder_encode_many_indices(native_session)
    try
        idx_cells = htm_native_call(native_session, 'encoder_encode_many_indices', enc_handle, values);
        idx_cells = normalize_idx_cells(idx_cells, numel(values));
        return;
    catch ME
        if ~is_unknown_bridge_command_error(ME)
            rethrow(ME);
        end
        supports_encoder_encode_many_indices(native_session, false);
    end
end

encoded_matrix = htm_native_call(native_session, 'encoder_encode_many', enc_handle, values);
idx_cells = htm_sparse_matrix_to_index_cells(encoded_matrix);
end

function idx_cells = normalize_idx_cells(idx_cells, expected_count)
% NORMALIZE_IDX_CELLS - Normalize idx cells while preserving behavior.
if ~iscell(idx_cells) || numel(idx_cells) ~= expected_count
    error('htm_ecg_record_process:HTMExecutionFailed', ...
        'encoder_encode_many_indices returned an invalid cell payload.');
end
idx_cells = reshape(idx_cells, 1, []);
for i = 1:expected_count
    if isempty(idx_cells{i})
        idx_cells{i} = [];
    else
        idx_cells{i} = double(idx_cells{i}(:));
    end
end
end

function tf = supports_encoder_encode_many_indices(native_session, forced_value)
% SUPPORTS_ENCODER_ENCODE_MANY_INDICES - Support supports encoder encode many indices within the ECG algorithm implementation.
persistent support_cache
if isempty(support_cache)
    support_cache = containers.Map('KeyType', 'char', 'ValueType', 'logical');
end

key = bridge_cache_key(native_session);
if nargin >= 2
    support_cache(key) = logical(forced_value);
    tf = support_cache(key);
    return;
end

if isKey(support_cache, key)
    tf = support_cache(key);
    return;
end

tf = false;
try
    info = htm_native_call(native_session, 'bridge_info');
    if isstruct(info) && isfield(info, 'commands')
        tf = any(strcmpi(string(info.commands(:)), "encoder_encode_many_indices"));
    end
catch
    tf = false;
end
support_cache(key) = tf;
end

function key = bridge_cache_key(native_session)
% BRIDGE_CACHE_KEY - Support bridge cache key within the ECG algorithm implementation.
native_session = htm_resolve_native_session(native_session);
key = char(string(native_session.runner_key));
end

function tf = is_unknown_bridge_command_error(ME)
% IS_UNKNOWN_BRIDGE_COMMAND_ERROR - Support is unknown bridge command error within the ECG algorithm implementation.
msg = lower(char(string(ME.message)));
id = lower(char(string(ME.identifier)));
tf = contains(msg, 'unknown bridge command') || contains(msg, 'unknown command') || ...
    contains(id, 'unknowncommand');
end
