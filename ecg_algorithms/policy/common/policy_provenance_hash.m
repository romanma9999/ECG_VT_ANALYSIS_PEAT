function hash_value = policy_provenance_hash(value)
% POLICY_PROVENANCE_HASH Stable SHA-256 hash for policy provenance payloads.
% Reference: ./specs/core/input_spec.md
% MATLAB R2024b baseline.

try
    encoded = jsonencode(order_value(value));
catch ME
    error('policy_provenance_hash:EncodeFailed', ...
        'Could not encode policy provenance payload: %s', ME.message);
end

try
    digest = java.security.MessageDigest.getInstance('SHA-256');
    digest.update(uint8(encoded));
    bytes = typecast(digest.digest(), 'uint8');
    hash_value = lower(reshape(dec2hex(bytes, 2).', 1, []));
catch ME
    error('policy_provenance_hash:HashFailed', ...
        'Could not compute policy provenance hash: %s', ME.message);
end
end

function out = order_value(in)
if isstruct(in)
    if isempty(in)
        out = in;
        return;
    end
    out = orderfields(in);
    fields = fieldnames(out);
    for idx = 1:numel(out)
        for field_idx = 1:numel(fields)
            out(idx).(fields{field_idx}) = order_value(out(idx).(fields{field_idx}));
        end
    end
elseif iscell(in)
    out = cell(size(in));
    for idx = 1:numel(in)
        out{idx} = order_value(in{idx});
    end
else
    out = in;
end
end
