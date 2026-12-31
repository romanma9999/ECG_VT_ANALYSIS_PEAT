function state = f0_state_contract(action, varargin)
% F0_STATE_CONTRACT Construct and validate algorithm-neutral saved F0 state.
% Reference: ./specs/core/input_spec.md and ./specs/core/error_handling_rules.md.

switch char(lower(string(action)))
    case 'schema_version'
        state = 'f0_state.v1';
    case 'fields'
        state = required_fields();
    case 'create'
        state = varargin{1};
        if ~isfield(state, 'schema_version')
            state.schema_version = f0_state_contract('schema_version');
        end
        state = validate_state(state);
    case 'validate'
        state = validate_state(varargin{1});
    case 'from_legacy'
        state = from_legacy(varargin{1}, legacy_decision(varargin));
    otherwise
        error('f0_state_contract:BadAction', ...
            'Unsupported F0 state contract action.');
end
end

function fields = required_fields()
fields = {'schema_version', 'algorithm_key', ...
    'f0_predicted_true_alarm', 'vt_specific_predicted_true_alarm', ...
    'vt_specific_available', 'algorithm_ready', 'status', ...
    'failure_reason', 'decision_source', 'decision_rule_triggered', ...
    'decision_window_provenance', 'source_state_schema_version', ...
    'source_state_provenance'};
end

function state = validate_state(state)
id = 'f0_state_contract:InvalidState';
if ~isstruct(state) || ~isscalar(state) || ...
        ~all(isfield(state, required_fields()))
    error(id, 'f0_state must be a complete scalar struct.');
end
if ~strcmp(text(state.schema_version, 'schema_version', id), ...
        f0_state_contract('schema_version'))
    error('f0_state_contract:SchemaMismatch', ...
        'f0_state.schema_version must be f0_state.v1.');
end
state.algorithm_key = f0_algorithm_contract( ...
    'normalize', state.algorithm_key);
state.f0_predicted_true_alarm = logical_scalar( ...
    state.f0_predicted_true_alarm, 'f0_predicted_true_alarm', id);
state.vt_specific_predicted_true_alarm = logical_scalar( ...
    state.vt_specific_predicted_true_alarm, ...
    'vt_specific_predicted_true_alarm', id);
state.vt_specific_available = logical_scalar( ...
    state.vt_specific_available, 'vt_specific_available', id);
state.algorithm_ready = logical_scalar( ...
    state.algorithm_ready, 'algorithm_ready', id);
if state.vt_specific_predicted_true_alarm && ~state.vt_specific_available
    error(id, ...
        'vt_specific_predicted_true_alarm requires vt_specific_available=true.');
end
state.status = text(state.status, 'status', id);
state.failure_reason = text(state.failure_reason, 'failure_reason', id);
state.decision_source = text(state.decision_source, 'decision_source', id);
state.decision_rule_triggered = text( ...
    state.decision_rule_triggered, 'decision_rule_triggered', id);
state.source_state_schema_version = text( ...
    state.source_state_schema_version, 'source_state_schema_version', id);
if ~isstruct(state.decision_window_provenance) || ...
        ~isscalar(state.decision_window_provenance)
    error(id, 'decision_window_provenance must be a scalar struct.');
end
if ~isstruct(state.source_state_provenance) || ...
        ~isscalar(state.source_state_provenance)
    error(id, 'source_state_provenance must be a scalar struct.');
end
if state.algorithm_ready && ~isempty(strtrim(state.failure_reason))
    error(id, 'Ready F0 state must not carry a failure reason.');
end
if ~state.algorithm_ready && isempty(strtrim(state.failure_reason))
    error(id, 'Unavailable F0 state requires a non-empty failure reason.');
end
end

function state = from_legacy(legacy, decision)
legacy = fuzzy_algebra_state_contract('validate', legacy);
state = f0_state_contract('create', struct( ...
    'algorithm_key', 'cinc2015_fuzzy_algebra', ...
    'f0_predicted_true_alarm', legacy.f0_predicted_true_alarm, ...
    'vt_specific_predicted_true_alarm', ...
        legacy.vt_specific_predicted_true_alarm, ...
    'vt_specific_available', legacy.vt_specific_available, ...
    'algorithm_ready', legacy.fuzzy_algebra_ready, ...
    'status', ready_status(legacy.fuzzy_algebra_ready), ...
    'failure_reason', legacy.failure_reason, ...
    'decision_source', optional_decision_text(decision, ...
        'decision_source'), ...
    'decision_rule_triggered', optional_decision_text(decision, ...
        'decision_rule_triggered', legacy.source_decision_rule_triggered), ...
    'decision_window_provenance', optional_decision_struct( ...
        decision, 'window_metadata'), ...
    'source_state_schema_version', legacy.schema_version, ...
    'source_state_provenance', struct( ...
        'adapter', 'fuzzy_algebra_state.v2_to_f0_state.v1', ...
        'source_contract', legacy.source_state_schema_version, ...
        'artifact_origin', 'legacy_unnamespaced')));
end

function decision = legacy_decision(args)
decision = struct();
if numel(args) >= 2
    decision = args{2};
end
if ~isstruct(decision) || ~isscalar(decision)
    error('f0_state_contract:InvalidLegacyDecision', ...
        'Legacy decision provenance must be a scalar struct.');
end
end

function value = ready_status(ready)
if ready, value = 'ok'; else, value = 'unavailable'; end
end

function value = optional_decision_text(s, name, fallback)
if nargin < 3, fallback = ''; end
value = fallback;
if isfield(s, name) && ...
        (ischar(s.(name)) || (isstring(s.(name)) && isscalar(s.(name))))
    value = char(string(s.(name)));
end
end

function value = optional_decision_struct(s, name)
value = struct();
if isfield(s, name) && isstruct(s.(name)) && isscalar(s.(name))
    value = s.(name);
end
end

function value = logical_scalar(value, field_name, id)
if ~((islogical(value) || isnumeric(value)) && isscalar(value) && ...
        isfinite(value) && ismember(value, [false, true]))
    error(id, '%s must be a scalar logical.', field_name);
end
value = logical(value);
end

function value = text(value, field_name, id)
if ~(ischar(value) || (isstring(value) && isscalar(value)))
    error(id, '%s must be scalar text.', field_name);
end
value = char(string(value));
end
