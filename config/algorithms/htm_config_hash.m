function hash = htm_config_hash(cfg)
% HTM_CONFIG_HASH Compute the deterministic SHA-256 hash of canonical plain data.

if contains_function_handle(cfg)
    error('htm_config_hash:PersistedFunctionHandle', ...
        'Canonical HTM configuration must contain plain data only.');
end
payload = jsonencode(canonicalize(cfg));
digest = java.security.MessageDigest.getInstance('SHA-256');
digest.update(uint8(unicode2native(payload, 'UTF-8')));
hash = lower(reshape(dec2hex(typecast(digest.digest(), 'uint8'), 2).', 1, []));
end

function value = canonicalize(value)
if isstruct(value)
    value = orderfields(value);
    names = fieldnames(value);
    for item_idx = 1:numel(value)
        for field_idx = 1:numel(names)
            name = names{field_idx};
            value(item_idx).(name) = canonicalize(value(item_idx).(name));
        end
    end
elseif iscell(value)
    for idx = 1:numel(value)
        value{idx} = canonicalize(value{idx});
    end
end
end

function tf = contains_function_handle(value)
tf = isa(value, 'function_handle');
if tf
    return;
end
if isstruct(value)
    names = fieldnames(value);
    for item_idx = 1:numel(value)
        for field_idx = 1:numel(names)
            if contains_function_handle(value(item_idx).(names{field_idx}))
                tf = true;
                return;
            end
        end
    end
elseif iscell(value)
    for idx = 1:numel(value)
        if contains_function_handle(value{idx})
            tf = true;
            return;
        end
    end
end
end
