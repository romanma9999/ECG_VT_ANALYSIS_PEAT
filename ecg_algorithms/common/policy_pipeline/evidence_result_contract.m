function result = evidence_result_contract(action, varargin)
% EVIDENCE_RESULT_CONTRACT Construct and validate shared evidence results.
% Reference: ./specs/core/input_spec.md and ./specs/core/error_handling_rules.md.

switch char(lower(string(action)))
    case 'schema_version'
        result = 'evidence_result.v1';
    case 'fields'
        result = required_fields();
    case 'create'
        result = varargin{1};
        if ~isfield(result, 'schema_version')
            result.schema_version = evidence_result_contract('schema_version');
        end
        result = validate_result(result);
    case 'validate'
        result = validate_result(varargin{1});
    otherwise
        error('evidence_result_contract:BadAction', ...
            'Unsupported evidence-result contract action.');
end
end

function fields = required_fields()
fields = {'schema_version', 'evidence_result_id', ...
    'anomaly_decision_result_id', 'evidence_profile', ...
    'evidence_profile_version', 'temporal_scope', 'requested_window_sec', ...
    'effective_window_sec', 'beat_count_considered', 'record_duration_sec', ...
    'evaluation_status', 'unavailable_reason', 'metrics', 'runtime_sec'};
end

function result = validate_result(result)
id = 'evidence_result_contract:InvalidResult';
policy_pipeline_contract_support('require_fields', result, required_fields(), id, ...
    'evidence_result');
if ~ismember(result.schema_version, {'evidence_result.v1', 'evidence_result.v2'})
    error('evidence_result_contract:SchemaMismatch', ...
        'evidence_result.schema_version must be evidence_result.v1 or evidence_result.v2.');
end
result.evidence_result_id = policy_pipeline_contract_support('id', ...
    result.evidence_result_id, id, 'evidence_result_id', false);
result.anomaly_decision_result_id = policy_pipeline_contract_support('id', ...
    result.anomaly_decision_result_id, id, 'anomaly_decision_result_id', false);
descriptor = policy_pipeline_registry('descriptor', 'evidence_profile', ...
    result.evidence_profile);
result.evidence_profile = descriptor.policy_id;
if ~strcmp(char(string(result.evidence_profile_version)), descriptor.version) || ...
        ~strcmp(char(string(result.temporal_scope)), descriptor.temporal_scope)
    error(id, 'Evidence profile version and temporal scope must match the registry.');
end
status = char(lower(string(result.evaluation_status)));
if ~ismember(status, {'available', 'unavailable'})
    error(id, 'evaluation_status must be available or unavailable.');
end
result.evaluation_status = status;
result.unavailable_reason = char(string(result.unavailable_reason));
if strcmp(status, 'unavailable') && isempty(result.unavailable_reason)
    error(id, 'Unavailable evidence requires unavailable_reason.');
end
if strcmp(result.schema_version, 'evidence_result.v2') && strcmp(status, 'unavailable')
    validate_optional_window(result.requested_window_sec, 'requested_window_sec', id);
    validate_optional_window(result.effective_window_sec, 'effective_window_sec', id);
else
    validate_window(result.requested_window_sec, 'requested_window_sec', id);
    validate_window(result.effective_window_sec, 'effective_window_sec', id);
end
if ~(isnumeric(result.record_duration_sec) && isscalar(result.record_duration_sec) && ...
        isfinite(result.record_duration_sec) && result.record_duration_sec > 0) || ...
        (all(isfinite(result.effective_window_sec)) && ...
        result.effective_window_sec(2) > result.record_duration_sec + eps(result.record_duration_sec))
    error(id, 'record_duration_sec must contain the effective evidence window.');
end
if ~(isnumeric(result.beat_count_considered) && ...
        isscalar(result.beat_count_considered) && ...
        isfinite(result.beat_count_considered) && ...
        result.beat_count_considered >= double(strcmp(status, 'available')) && ...
        result.beat_count_considered == fix(result.beat_count_considered))
    error(id, 'beat_count_considered must be a positive integer.');
end
if ~isstruct(result.metrics) || ~isscalar(result.metrics) || ...
        ~isfield(result.metrics, 'decision_window_record_score')
    error(id, 'Evidence metrics must contain decision_window_record_score.');
end
policy_pipeline_contract_support('runtime', result.runtime_sec, id);
end

function validate_optional_window(value, name, id)
if isnumeric(value) && isequal(size(value), [1, 2]) && all(isnan(value))
    return;
end
validate_window(value, name, id);
end

function validate_window(value, name, id)
if ~(isnumeric(value) && isequal(size(value), [1, 2]) && ...
        all(isfinite(value)) && value(1) >= 0 && value(2) > value(1))
    error(id, '%s must be a finite increasing [start,end] interval.', name);
end
end
