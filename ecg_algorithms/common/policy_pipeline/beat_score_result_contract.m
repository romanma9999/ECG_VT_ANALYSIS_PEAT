function result = beat_score_result_contract(action, varargin)
% BEAT_SCORE_RESULT_CONTRACT Construct and validate reusable beat scores.
% Reference: ./specs/core/input_spec.md
switch char(lower(string(action)))
    case 'schema_version'
        result = 'beat_score_result.v1';
    case 'fields'
        result = required_fields();
    case 'create'
        result = varargin{1};
        if ~isfield(result, 'schema_version')
            result.schema_version = beat_score_result_contract('schema_version');
        end
        result = validate_result(result, varargin{2:end});
    case 'validate'
        result = validate_result(varargin{:});
    otherwise
        error('beat_score_result_contract:BadAction', ...
            'Unsupported beat score result action.');
end
end

function fields = required_fields()
fields = {'schema_version', 'score_result_id', 'execution_id', 'source_id', ...
    'reducer_id', 'reducer_version', 'lead_names', 'lead_types', ...
    'beat_start_idx', 'beat_end_idx', 'per_lead_beat_anomaly', ...
    'beat_thresholds', 'diagnostics', 'runtime_sec'};
end

function result = validate_result(result, varargin)
id = 'beat_score_result_contract:InvalidResult';
policy_pipeline_contract_support('require_fields', result, required_fields(), id, ...
    'beat_score_result');
if ~strcmp(result.schema_version, beat_score_result_contract('schema_version'))
    error('beat_score_result_contract:SchemaMismatch', ...
        'beat_score_result.schema_version must be beat_score_result.v1.');
end
result.score_result_id = policy_pipeline_contract_support('id', ...
    result.score_result_id, id, 'score_result_id', false);
result.execution_id = policy_pipeline_contract_support('id', ...
    result.execution_id, id, 'execution_id', false);
source = policy_pipeline_registry('descriptor', 'score_source', result.source_id);
reducer = policy_pipeline_registry('descriptor', 'beat_reducer', result.reducer_id);
result.source_id = source.policy_id;
result.reducer_id = reducer.policy_id;
result.reducer_version = char(string(result.reducer_version));
if ~strcmp(result.reducer_version, reducer.version)
    error(id, 'reducer_version must match the registered reducer descriptor version.');
end
[result.lead_names, result.lead_types] = policy_pipeline_contract_support( ...
    'leads', result.lead_names, result.lead_types, id);
[result.beat_start_idx, result.beat_end_idx] = policy_pipeline_contract_support( ...
    'beat_grid', result.beat_start_idx, result.beat_end_idx, id);
scores = result.per_lead_beat_anomaly;
beat_count = numel(result.beat_start_idx);
lead_count = numel(result.lead_names);
policy_pipeline_contract_support('unit_range', scores, id, ...
    'per_lead_beat_anomaly', false);
if ~ismatrix(scores) || ~isequal(size(scores), [beat_count, lead_count])
    error(id, 'per_lead_beat_anomaly must be B-by-L.');
end
thresholds = result.beat_thresholds;
policy_pipeline_contract_support('unit_range', thresholds, id, ...
    'beat_thresholds', false);
if ~(isscalar(thresholds) || isvector(thresholds) && numel(thresholds) == lead_count)
    error(id, 'beat_thresholds must be scalar or contain one threshold per lead.');
end
result.beat_thresholds = thresholds(:).';
policy_pipeline_contract_support('diagnostics', result.diagnostics, id, 'diagnostics');
policy_pipeline_contract_support('runtime', result.runtime_sec, id);
if ~isempty(varargin)
    detector = validate_normalized_detector_result(varargin{1});
    validate_detector_reference(result, detector, id);
end
end

function validate_detector_reference(result, detector, id)
if ~strcmp(result.execution_id, detector.execution_id) || ...
        ~any(strcmp({detector.score_sources.source_id}, result.source_id)) || ...
        ~isequal(result.beat_start_idx, detector.beat_start_idx) || ...
        ~isequal(result.beat_end_idx, detector.beat_end_idx) || ...
        ~isequal(result.lead_names, detector.lead_names) || ...
        ~isequal(result.lead_types, detector.lead_types)
    error(id, 'beat_score_result references do not match normalized_detector_result.');
end
end
