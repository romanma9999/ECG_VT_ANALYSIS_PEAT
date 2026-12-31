function varargout = policy_pipeline_contract_support(action, varargin)
% POLICY_PIPELINE_CONTRACT_SUPPORT Shared result-contract validation helpers.
switch char(lower(string(action)))
    case 'require_fields'
        value = varargin{1}; required = varargin{2}; id = varargin{3}; label = varargin{4};
        if ~isstruct(value) || ~isscalar(value) || ~all(isfield(value, required))
            error(id, '%s must contain the complete shared result contract.', label);
        end
    case 'text_list'
        raw = varargin{1}; id = varargin{2}; field = varargin{3}; allow_empty = varargin{4};
        if ischar(raw) || (isstring(raw) && isscalar(raw))
            values = {char(string(raw))};
        elseif isstring(raw)
            values = cellstr(raw(:).');
        elseif iscell(raw)
            values = cell(1, numel(raw));
            for idx = 1:numel(raw)
                item = raw{idx};
                if ~(ischar(item) || (isstring(item) && isscalar(item)))
                    error(id, '%s entries must be character vectors or string scalars.', field);
                end
                values{idx} = char(string(item));
            end
        else
            error(id, '%s must be a text array.', field);
        end
        values = cellfun(@(x) strtrim(x), values, 'UniformOutput', false);
        if (~allow_empty && isempty(values)) || any(cellfun(@isempty, values))
            error(id, '%s must contain non-empty text values.', field);
        end
        varargout{1} = values;
    case 'beat_grid'
        starts = double(varargin{1}(:)); ends = double(varargin{2}(:)); id = varargin{3};
        if isempty(starts) || numel(starts) ~= numel(ends) || ...
                any(~isfinite(starts)) || any(~isfinite(ends)) || ...
                any(starts < 1) || any(starts ~= fix(starts)) || ...
                any(ends ~= fix(ends)) || any(ends < starts) || ...
                any(starts(2:end) <= ends(1:end-1))
            error(id, 'Beat start/end indices must define one positive ordered non-overlapping grid.');
        end
        varargout = {starts, ends};
    case 'leads'
        names = policy_pipeline_contract_support('text_list', varargin{1}, ...
            varargin{3}, 'lead_names', false);
        types = policy_pipeline_contract_support('text_list', varargin{2}, ...
            varargin{3}, 'lead_types', false);
        if numel(names) ~= numel(types)
            error(varargin{3}, 'lead_names and lead_types must have matching lengths.');
        end
        varargout = {names, types};
    case 'unit_range'
        value = varargin{1}; id = varargin{2}; field = varargin{3}; allow_empty = varargin{4};
        if (~allow_empty && isempty(value)) || ~isnumeric(value) || ...
                any(~isfinite(value(:))) || any(value(:) < 0 | value(:) > 1)
            error(id, '%s must contain finite numeric values in [0,1].', field);
        end
    case 'runtime'
        value = varargin{1}; id = varargin{2};
        if ~(isnumeric(value) && isscalar(value) && isfinite(value) && value >= 0)
            error(id, 'runtime_sec must be a finite nonnegative scalar.');
        end
    case 'id'
        value = char(string(varargin{1})); id = varargin{2}; field = varargin{3}; allow_empty = varargin{4};
        if isempty(value) && allow_empty
            varargout{1} = value;
            return;
        end
        if ~is_readable_policy_pipeline_id(value)
            error(id, '%s must be a readable non-hash identifier.', field);
        end
        varargout{1} = value;
    case 'diagnostics'
        value = varargin{1}; id = varargin{2}; field = varargin{3};
        if ~isstruct(value) || ~isscalar(value)
            error(id, '%s must be a scalar diagnostics struct.', field);
        end
    otherwise
        error('policy_pipeline_contract_support:BadAction', ...
            'Unsupported contract-support action.');
end
end
