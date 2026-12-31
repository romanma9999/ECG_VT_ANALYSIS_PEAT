function result = normalized_detector_result_contract(action, varargin)
% NORMALIZED_DETECTOR_RESULT_CONTRACT Construct and validate detector output.
% Reference: ./specs/core/input_spec.md
switch char(lower(string(action)))
    case 'schema_version'
        result = 'normalized_detector_result.v1';
    case 'fields'
        result = required_fields();
    case 'create'
        result = varargin{1};
        if ~isfield(result, 'schema_version')
            result.schema_version = normalized_detector_result_contract('schema_version');
        end
        result = validate_result(result);
    case 'validate'
        result = validate_result(varargin{1});
    otherwise
        error('normalized_detector_result_contract:BadAction', ...
            'Unsupported normalized detector result action.');
end
end

function fields = required_fields()
fields = {'schema_version', 'execution_id', 'algorithm', 'variant', 'fs', ...
    'lead_names', 'lead_types', 'beat_start_idx', 'beat_end_idx', ...
    'score_sources', 'diagnostics', 'runtime_sec'};
end

function result = validate_result(result)
id = 'normalized_detector_result_contract:InvalidResult';
policy_pipeline_contract_support('require_fields', result, required_fields(), id, ...
    'normalized_detector_result');
if ~strcmp(result.schema_version, normalized_detector_result_contract('schema_version'))
    error('normalized_detector_result_contract:SchemaMismatch', ...
        'normalized_detector_result.schema_version must be normalized_detector_result.v1.');
end
result.execution_id = policy_pipeline_contract_support('id', result.execution_id, ...
    id, 'execution_id', false);
result.algorithm = char(lower(string(result.algorithm)));
result.variant = char(lower(string(result.variant)));
if ~ismember(result.algorithm, {'am', 'htm'}) || ...
        (strcmp(result.algorithm, 'am') && ~isempty(result.variant)) || ...
        (strcmp(result.algorithm, 'htm') && ...
        ~ismember(result.variant, {'sample_stream', 'beat_segment'}))
    error(id, 'algorithm and variant provenance are invalid.');
end
if ~(isnumeric(result.fs) && isscalar(result.fs) && isfinite(result.fs) && result.fs > 0)
    error(id, 'fs must be a positive finite scalar.');
end
[result.lead_names, result.lead_types] = policy_pipeline_contract_support( ...
    'leads', result.lead_names, result.lead_types, id);
[result.beat_start_idx, result.beat_end_idx] = policy_pipeline_contract_support( ...
    'beat_grid', result.beat_start_idx, result.beat_end_idx, id);
validate_score_sources(result);
policy_pipeline_contract_support('diagnostics', result.diagnostics, id, 'diagnostics');
policy_pipeline_contract_support('runtime', result.runtime_sec, id);
end

function validate_score_sources(result)
id = 'normalized_detector_result_contract:InvalidScoreSource';
sources = result.score_sources;
required = {'source_id', 'input_domain', 'values_by_lead', ...
    'alignment_by_lead', 'diagnostics'};
if ~isstruct(sources) || isempty(sources) || ~all(isfield(sources, required))
    error(id, 'score_sources must be a non-empty complete struct array.');
end
source_ids = cell(1, numel(sources));
beat_count = numel(result.beat_start_idx);
lead_count = numel(result.lead_names);
for source_idx = 1:numel(sources)
    descriptor = policy_pipeline_registry('descriptor', 'score_source', ...
        sources(source_idx).source_id);
    source_ids{source_idx} = descriptor.policy_id;
    domain = char(lower(string(sources(source_idx).input_domain)));
    if ~any(strcmp(descriptor.supported_input_domains, domain))
        error(id, 'Score source %s does not support input domain %s.', ...
            descriptor.policy_id, domain);
    end
    if strcmp(descriptor.policy_id, 'anomaly_likelihood') && ...
            (~strcmp(result.algorithm, 'htm') || ~strcmp(result.variant, 'sample_stream'))
        error(id, 'anomaly_likelihood requires HTM sample_stream provenance.');
    end
    values = sources(source_idx).values_by_lead;
    alignments = sources(source_idx).alignment_by_lead;
    if ~iscell(values) || numel(values) ~= lead_count || ...
            ~iscell(alignments) || numel(alignments) ~= lead_count
        error(id, 'values_by_lead and alignment_by_lead must contain one entry per lead.');
    end
    for lead_idx = 1:lead_count
        policy_pipeline_contract_support('unit_range', values{lead_idx}, id, ...
            'values_by_lead', false);
        validate_alignment(alignments{lead_idx}, values{lead_idx}, beat_count, id);
    end
    policy_pipeline_contract_support('diagnostics', sources(source_idx).diagnostics, ...
        id, 'score_source.diagnostics');
end
if numel(unique(source_ids)) ~= numel(source_ids)
    error(id, 'score_sources.source_id values must be unique.');
end
end

function validate_alignment(alignment, values, beat_count, id)
if ~isstruct(alignment) || ~isscalar(alignment)
    error(id, 'Each score-source alignment must be a scalar struct.');
end
if isfield(alignment, 'primitive_to_beat')
    mapping = alignment.primitive_to_beat(:);
    valid_length = any(numel(mapping) == [numel(values), size(values, 1), size(values, 2)]);
    if ~isnumeric(mapping) || ~valid_length || any(~isfinite(mapping)) || ...
            any(mapping ~= fix(mapping)) || any(mapping < 1 | mapping > beat_count)
        error(id, 'primitive_to_beat must align primitive values to the detector beat grid.');
    end
elseif isfield(alignment, 'time_sec')
    times = alignment.time_sec(:);
    valid_length = any(numel(times) == [numel(values), size(values, 1), size(values, 2)]);
    if ~isnumeric(times) || ~valid_length || any(~isfinite(times)) || any(times < 0)
        error(id, 'time_sec must align primitive values to nonnegative time.');
    end
else
    error(id, 'Each alignment requires primitive_to_beat or time_sec.');
end
end
