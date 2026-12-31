function value = f0_algorithm_contract(action, varargin)
% F0_ALGORITHM_CONTRACT Own canonical selectable CINC2015 F0 identity.
% Reference: ./specs/core/parameter_validation_rules.md and
% ./specs/core/error_handling_rules.md.

switch char(lower(string(action)))
    case 'default'
        value = 'cinc2015_fuzzy_algebra';
    case 'supported'
        value = {'cinc2015_fuzzy_algebra', 'cinc2015_logic_ml'};
    case 'normalize'
        value = normalize_key(varargin{1});
    case 'descriptor'
        key = normalize_key(varargin{1});
        switch key
            case 'cinc2015_fuzzy_algebra'
                processor = @cinc2015_fuzzy_algebra_record_process;
            case 'cinc2015_logic_ml'
                processor = @cinc2015_logic_ml_record_process;
        end
        value = struct( ...
            'algorithm_key', key, ...
            'record_processor', processor, ...
            'artifact_layout', 'algorithm_namespaced');
    otherwise
        error('f0_algorithm_contract:BadAction', ...
            'Unsupported F0 algorithm contract action.');
end
end

function value = normalize_key(raw)
if ~(ischar(raw) || (isstring(raw) && isscalar(raw)))
    error('f0_algorithm_contract:InvalidAlgorithm', ...
        'f0_algorithm must be non-empty scalar text.');
end
value = lower(strtrim(char(string(raw))));
if ~ismember(value, f0_algorithm_contract('supported'))
    error('f0_algorithm_contract:UnsupportedAlgorithm', ...
        ['f0_algorithm must be cinc2015_fuzzy_algebra or ' ...
        'cinc2015_logic_ml.']);
end
end
