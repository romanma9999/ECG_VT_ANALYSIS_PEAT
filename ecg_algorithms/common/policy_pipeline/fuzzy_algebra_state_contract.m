function state = fuzzy_algebra_state_contract(action, varargin)
% FUZZY_ALGEBRA_STATE_CONTRACT Construct and validate the shared F0/VT state.
% Reference: ./specs/core/input_spec.md and ./specs/core/error_handling_rules.md.

switch char(lower(string(action)))
    case 'schema_version'
        state = 'fuzzy_algebra_state.v2';
    case 'fields'
        state = required_fields();
    case 'create'
        state = varargin{1};
        if ~isfield(state, 'schema_version')
            state.schema_version = fuzzy_algebra_state_contract('schema_version');
        end
        state = validate_state(state);
    case 'validate'
        state = validate_state(varargin{1});
    otherwise
        error('fuzzy_algebra_state_contract:BadAction', ...
            'Unsupported fuzzy-algebra state contract action.');
end
end

function fields = required_fields()
fields = {'schema_version', 'f0_predicted_true_alarm', ...
    'vt_specific_predicted_true_alarm', 'vt_specific_available', ...
    'fuzzy_algebra_ready', 'failure_reason', ...
    'source_state_schema_version', 'source_decision_rule_triggered'};
end

function state = validate_state(state)
id = 'fuzzy_algebra_state_contract:InvalidState';
if ~isstruct(state) || ~isscalar(state) || ...
        ~all(isfield(state, required_fields()))
    error(id, 'fuzzy_algebra_state must be a complete scalar struct.');
end
if ~strcmp(char(string(state.schema_version)), ...
        fuzzy_algebra_state_contract('schema_version'))
    error('fuzzy_algebra_state_contract:SchemaMismatch', ...
        'fuzzy_algebra_state.schema_version must be fuzzy_algebra_state.v2.');
end

state.f0_predicted_true_alarm = logical_scalar( ...
    state.f0_predicted_true_alarm, 'f0_predicted_true_alarm', id);
state.vt_specific_predicted_true_alarm = logical_scalar( ...
    state.vt_specific_predicted_true_alarm, ...
    'vt_specific_predicted_true_alarm', id);
state.vt_specific_available = logical_scalar( ...
    state.vt_specific_available, 'vt_specific_available', id);
state.fuzzy_algebra_ready = logical_scalar( ...
    state.fuzzy_algebra_ready, 'fuzzy_algebra_ready', id);
if state.vt_specific_predicted_true_alarm && ~state.vt_specific_available
    error(id, ...
        'vt_specific_predicted_true_alarm requires vt_specific_available=true.');
end
state.source_state_schema_version = optional_text( ...
    state.source_state_schema_version, 'source_state_schema_version', id);
state.source_decision_rule_triggered = optional_text( ...
    state.source_decision_rule_triggered, 'source_decision_rule_triggered', id);
state.failure_reason = optional_text(state.failure_reason, 'failure_reason', id);
if state.fuzzy_algebra_ready && ~isempty(strtrim(state.failure_reason))
    error(id, 'Ready fuzzy-algebra state must not carry a failure reason.');
end
if ~state.fuzzy_algebra_ready && isempty(strtrim(state.failure_reason))
    error(id, 'Unavailable fuzzy-algebra state requires a failure reason.');
end
end

function value = logical_scalar(value, field_name, id)
if ~((islogical(value) || isnumeric(value)) && isscalar(value) && ...
        isfinite(value) && ismember(value, [false, true]))
    error(id, '%s must be a scalar logical.', field_name);
end
value = logical(value);
end

function value = optional_text(value, field_name, id)
if ~(ischar(value) || (isstring(value) && isscalar(value)))
    error(id, '%s must be text.', field_name);
end
value = char(string(value));
end
