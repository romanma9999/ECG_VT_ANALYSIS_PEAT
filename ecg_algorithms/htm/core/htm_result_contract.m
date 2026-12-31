function result = htm_result_contract(action, varargin)
% HTM_RESULT_CONTRACT Construct and validate the common branch/lead result shape.
% Reference: ./specs/core/input_spec.md

switch lower(char(string(action)))
    case 'fields'
        result = {'scores', 'diagnostics', 'variant', 'config_hash', ...
            'boundary_identity', 'alignment', 'score_sources'};
    case 'empty'
        result = build_result(varargin{1}, varargin{2}, [], [], struct(), ...
            struct(), empty_alignment(), empty_score_sources());
        result = validate_result(result);
    case 'create'
        result = build_result(varargin{:});
        result = validate_result(result);
    case 'validate'
        result = validate_result(varargin{1});
    otherwise
        error('htm_result_contract:BadAction', ...
            'Unsupported htm_result_contract action: %s.', action);
end
end

function result = build_result(variant, config_hash, beat_scores, per_sample_scores, ...
        diagnostics, boundary_identity, alignment, score_sources)
result.scores = struct('beat', beat_scores, 'per_sample', per_sample_scores);
result.diagnostics = diagnostics;
result.variant = char(lower(string(variant)));
result.config_hash = char(string(config_hash));
result.boundary_identity = boundary_identity;
result.alignment = alignment;
result.score_sources = score_sources;
end

function result = validate_result(result)
required = htm_result_contract('fields');
if ~isstruct(result) || ~isscalar(result) || ~all(isfield(result, required))
    error('htm_result_contract:BadShape', ...
        'HTM branch results must contain the complete common contract.');
end
if ~ismember(string(result.variant), ["sample_stream", "beat_segment"])
    error('htm_result_contract:BadVariant', ...
        'result.variant must be ''sample_stream'' or ''beat_segment''.');
end
if isempty(result.config_hash) || strlength(string(result.config_hash)) ~= 64
    error('htm_result_contract:BadConfigHash', ...
        'result.config_hash must be a 64-character SHA-256 digest.');
end
if ~isstruct(result.scores) || ...
        ~all(isfield(result.scores, {'beat', 'per_sample'}))
    error('htm_result_contract:BadScores', ...
        'result.scores must contain beat and per_sample evidence.');
end
validate_scores(result.scores.beat, 'beat');
validate_scores(result.scores.per_sample, 'per_sample');
if ~isstruct(result.diagnostics) || ~isscalar(result.diagnostics)
    error('htm_result_contract:BadDiagnostics', ...
        'result.diagnostics must be a scalar struct.');
end
if ~isstruct(result.boundary_identity) || ~isscalar(result.boundary_identity)
    error('htm_result_contract:BadBoundaryIdentity', ...
        'result.boundary_identity must be a scalar struct.');
end
if ~isstruct(result.alignment) || ~isscalar(result.alignment)
    error('htm_result_contract:BadAlignment', ...
        'result.alignment must be a scalar struct.');
end
validate_score_sources(result.score_sources, result.variant);
end

function validate_scores(value, label)
if ~isnumeric(value) || any(~isfinite(value(:))) || ...
        any(value(:) < 0 | value(:) > 1)
    error('htm_result_contract:BadScores', ...
        'result.scores.%s must contain finite values in [0,1].', label);
end
end

function validate_score_sources(sources, variant)
id = 'htm_result_contract:BadScores';
required = {'source_id', 'input_domain', 'values', 'alignment', 'diagnostics'};
if ~isstruct(sources) || isempty(sources) || ~all(isfield(sources, required))
    error(id, 'result.score_sources must be a non-empty complete struct array.');
end
source_ids = strings(1, numel(sources));
for source_idx = 1:numel(sources)
    source = sources(source_idx);
    descriptor = policy_pipeline_registry('descriptor', 'score_source', source.source_id);
    source_ids(source_idx) = string(descriptor.policy_id);
    input_domain = char(lower(string(source.input_domain)));
    if ~any(strcmp(descriptor.supported_input_domains, input_domain))
        error(id, 'Score source %s does not support input domain %s.', ...
            descriptor.policy_id, input_domain);
    end
    if strcmp(descriptor.policy_id, 'anomaly_likelihood') && ...
            ~strcmp(variant, 'sample_stream')
        error(id, 'anomaly_likelihood requires the sample_stream variant.');
    end
    validate_scores(source.values, 'score_sources.values');
    validate_source_alignment(source.alignment, source.values, id);
    if ~isstruct(source.diagnostics) || ~isscalar(source.diagnostics)
        error(id, 'score_sources.diagnostics must be a scalar struct.');
    end
end
if numel(unique(source_ids)) ~= numel(source_ids)
    error(id, 'result.score_sources source_id values must be unique.');
end
end

function validate_source_alignment(alignment, values, id)
if ~isstruct(alignment) || ~isscalar(alignment)
    error(id, 'Each score-source alignment must be a scalar struct.');
end
if isfield(alignment, 'primitive_to_beat')
    mapping = alignment.primitive_to_beat(:);
    if ~isnumeric(mapping) || numel(mapping) ~= numel(values) || ...
            any(~isfinite(mapping)) || any(mapping ~= fix(mapping)) || any(mapping < 1)
        error(id, 'primitive_to_beat must align each primitive value to a positive beat index.');
    end
elseif isfield(alignment, 'time_sec')
    times = alignment.time_sec(:);
    if ~isnumeric(times) || numel(times) ~= numel(values) || ...
            any(~isfinite(times)) || any(times < 0)
        error(id, 'time_sec must align each primitive value to nonnegative time.');
    end
else
    error(id, 'Each score-source alignment requires primitive_to_beat or time_sec.');
end
end

function alignment = empty_alignment()
alignment = struct('sample_grid_length', 0, ...
    'sample_domain', 'unassigned', 'shared_beat_grid', true);
end

function sources = empty_score_sources()
sources = struct( ...
    'source_id', 'raw_anomaly', ...
    'input_domain', 'sample_stream', ...
    'values', zeros(0, 1), ...
    'alignment', struct('time_sec', zeros(0, 1)), ...
    'diagnostics', struct());
end
