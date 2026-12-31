function value = get_field_or_default(struct_in, field_name, default_value, converter_fn)
% GET_FIELD_OR_DEFAULT - Get struct field value or return default if missing.
%
% Inputs:
%   struct_in     - struct to query
%   field_name    - name of field to look up
%   default_value - value to return if field is absent
%   converter_fn  - (optional) function handle to convert value (e.g., @double, @logical)
%
% Output:
%   value - field value (optionally converted) or default_value

if isfield(struct_in, field_name)
    value = struct_in.(field_name);
    if nargin >= 4 && ~isempty(converter_fn)
        value = converter_fn(value);
    end
else
    value = default_value;
end
end
