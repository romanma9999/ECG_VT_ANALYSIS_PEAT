function result = anomaly_decision_result_contract(action, varargin)
% ANOMALY_DECISION_RESULT_CONTRACT Construct and validate shared decisions.
% Reference: ./specs/core/input_spec.md and ./specs/core/error_handling_rules.md.
switch char(lower(string(action)))
    case 'schema_version'
        result = 'anomaly_decision_result.v1';
    case 'fields'
        result = required_fields();
    case 'create'
        result = varargin{1};
        if ~isfield(result, 'schema_version')
            result.schema_version = anomaly_decision_result_contract('schema_version');
        end
        result = validate_result(result, varargin{2:end});
    case 'validate'
        result = validate_result(varargin{:});
    otherwise
        error('anomaly_decision_result_contract:BadAction', ...
            'Unsupported anomaly decision result action.');
end
end

function fields = required_fields()
fields = {'schema_version', 'anomaly_decision_result_id', 'execution_id', ...
    'score_result_id', 'source_id', 'reducer_id', 'policy_id', ...
    'policy_version', 'lead_names', 'lead_types', 'beat_start_idx', ...
    'beat_end_idx', 'per_beat_anomaly_score', 'beat_threshold', ...
    'anomalous_beat_mask', 'per_lead_beat_anomaly', ...
    'available_capabilities', 'diagnostics', 'runtime_sec'};
end

function result = validate_result(result, varargin)
id = 'anomaly_decision_result_contract:InvalidResult';
policy_pipeline_contract_support('require_fields', result, required_fields(), id, ...
    'anomaly_decision_result');
if ~strcmp(result.schema_version, anomaly_decision_result_contract('schema_version'))
    error('anomaly_decision_result_contract:SchemaMismatch', ...
        'anomaly_decision_result.schema_version must be anomaly_decision_result.v1.');
end
result.anomaly_decision_result_id = policy_pipeline_contract_support('id', ...
    result.anomaly_decision_result_id, id, 'anomaly_decision_result_id', false);
result.execution_id = policy_pipeline_contract_support('id', ...
    result.execution_id, id, 'execution_id', false);
result.score_result_id = policy_pipeline_contract_support('id', ...
    result.score_result_id, id, 'score_result_id', true);
source = policy_pipeline_registry('descriptor', 'score_source', result.source_id);
policy = policy_pipeline_registry('descriptor', 'anomaly_decision_policy', ...
    result.policy_id);
result.source_id = source.policy_id;
result.policy_id = policy.policy_id;
result.reducer_id = char(string(result.reducer_id));
if isempty(result.score_result_id)
    if policy.uses_selected_beat_reducer
        error(id, 'Beat-domain policies require score_result_id.');
    end
    if ~isempty(result.reducer_id) && ~strcmp(result.reducer_id, policy.owned_reducer_id)
        error(id, 'Primitive policies require an empty or descriptor-owned reducer_id.');
    end
    result.reducer_id = policy.owned_reducer_id;
else
    reducer = policy_pipeline_registry('descriptor', 'beat_reducer', result.reducer_id);
    result.reducer_id = reducer.policy_id;
    if ~policy.uses_selected_beat_reducer
        error(id, 'Primitive policies must not reference beat_score_result.');
    end
end
result.policy_version = char(string(result.policy_version));
if ~strcmp(result.policy_version, policy.version)
    error(id, 'policy_version must match the registered policy descriptor version.');
end
[result.lead_names, result.lead_types] = policy_pipeline_contract_support( ...
    'leads', result.lead_names, result.lead_types, id);
[result.beat_start_idx, result.beat_end_idx] = policy_pipeline_contract_support( ...
    'beat_grid', result.beat_start_idx, result.beat_end_idx, id);
beat_count = numel(result.beat_start_idx);
lead_count = numel(result.lead_names);
scores = result.per_beat_anomaly_score;
policy_pipeline_contract_support('unit_range', scores, id, ...
    'per_beat_anomaly_score', false);
if ~isequal(size(scores), [beat_count, 1])
    error(id, 'per_beat_anomaly_score must be B-by-1.');
end
threshold = result.beat_threshold;
policy_pipeline_contract_support('unit_range', threshold, id, 'beat_threshold', false);
if ~(isscalar(threshold) || isequal(size(threshold), [beat_count, 1]))
    error(id, 'beat_threshold must be scalar or B-by-1.');
end
if isscalar(threshold)
    expanded_threshold = repmat(threshold, beat_count, 1);
else
    expanded_threshold = threshold;
end
if ~islogical(result.anomalous_beat_mask) || ...
        ~isequal(size(result.anomalous_beat_mask), [beat_count, 1]) || ...
        ~isequal(result.anomalous_beat_mask, scores >= expanded_threshold)
    error(id, 'anomalous_beat_mask must equal score >= threshold.');
end
per_lead = result.per_lead_beat_anomaly;
if ~isempty(per_lead)
    policy_pipeline_contract_support('unit_range', per_lead, id, ...
        'per_lead_beat_anomaly', false);
    if ~isequal(size(per_lead), [beat_count, lead_count])
        error(id, 'per_lead_beat_anomaly must be empty or B-by-L.');
    end
end
result.available_capabilities = policy_pipeline_contract_support('text_list', ...
    result.available_capabilities, id, 'available_capabilities', false);
if ~any(strcmp(result.available_capabilities, 'fused_beat_scores'))
    error(id, 'available_capabilities must include fused_beat_scores.');
end
if any(strcmp(result.available_capabilities, 'per_lead_scores')) && isempty(per_lead)
    error(id, 'per_lead_scores capability requires per_lead_beat_anomaly.');
end
heavy_fields = {'values_by_lead', 'alignment_by_lead', 'score_sources', ...
    'per_sample_anomaly', 'primitive_scores'};
if any(isfield(result, heavy_fields))
    error(id, 'anomaly_decision_result must not duplicate primitive detector arrays.');
end
policy_pipeline_contract_support('diagnostics', result.diagnostics, id, 'diagnostics');
policy_pipeline_contract_support('runtime', result.runtime_sec, id);
if ~isempty(varargin)
    detector = validate_normalized_detector_result(varargin{1});
    validate_detector_reference(result, detector, id);
end
if numel(varargin) >= 2 && ~isempty(varargin{2})
    beat_score = validate_beat_score_result(varargin{2});
    validate_score_reference(result, beat_score, id);
end
end

function validate_detector_reference(result, detector, id)
if ~strcmp(result.execution_id, detector.execution_id) || ...
        ~any(strcmp({detector.score_sources.source_id}, result.source_id)) || ...
        ~isequal(result.beat_start_idx, detector.beat_start_idx) || ...
        ~isequal(result.beat_end_idx, detector.beat_end_idx) || ...
        ~isequal(result.lead_names, detector.lead_names) || ...
        ~isequal(result.lead_types, detector.lead_types)
    error(id, 'anomaly_decision_result references do not match normalized_detector_result.');
end
end

function validate_score_reference(result, beat_score, id)
if isempty(result.score_result_id) || ...
        ~strcmp(result.score_result_id, beat_score.score_result_id) || ...
        ~strcmp(result.execution_id, beat_score.execution_id) || ...
        ~strcmp(result.source_id, beat_score.source_id) || ...
        ~strcmp(result.reducer_id, beat_score.reducer_id)
    error(id, 'anomaly_decision_result references do not match beat_score_result.');
end
end
