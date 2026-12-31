function normalized = normalize_detector_analysis_experiment_config(raw, detector_identity)
% NORMALIZE_DETECTOR_ANALYSIS_EXPERIMENT_CONFIG Normalize one detector experiment.
% Reference: ./specs/core/parameter_validation_rules.md and
% ./specs/core/error_handling_rules.md.
% MATLAB R2024b baseline.

if nargin < 1 || isempty(raw)
    raw = struct();
end
if ~isstruct(raw) || ~isscalar(raw)
    error('normalize_detector_analysis_experiment_config:InvalidConfig', ...
        'experiment_cfg must be a scalar struct.');
end
if nargin < 2 || ~isstruct(detector_identity) || ...
        ~isscalar(detector_identity)
    error('normalize_detector_analysis_experiment_config:InvalidDetectorIdentity', ...
        'detector_identity must be a scalar struct.');
end

allowed = {'detector', 'score_source', 'beat_reducer', ...
    'anomaly_decision_policy', 'policy_execution'};
unknown = setdiff(fieldnames(raw), allowed);
if ~isempty(unknown)
    error('normalize_detector_analysis_experiment_config:UnknownField', ...
        'Unknown experiment_cfg field: %s.', unknown{1});
end

algorithm = require_text(detector_identity, 'algorithm');
variant = optional_text(detector_identity, 'variant', '');
input_domain = require_text(detector_identity, 'input_domain');
validate_requested_detector(raw, algorithm, variant);

score_source = normalize_text_field(raw, 'score_source', 'raw_anomaly');
if ~strcmp(score_source, 'raw_anomaly')
    error('normalize_detector_analysis_experiment_config:UnsupportedScoreSource', ...
        'Standalone detector analysis supports only raw_anomaly.');
end
policy_id = normalize_text_field(raw, ...
    'anomaly_decision_policy', 'min_leads_agree');
policy = policy_pipeline_registry('descriptor', ...
    'anomaly_decision_policy', policy_id);
source = policy_pipeline_registry('descriptor', ...
    'score_source', score_source);
if ~any(strcmp(source.supported_input_domains, input_domain))
    error('normalize_detector_analysis_experiment_config:InvalidCombination', ...
        'Score source %s is incompatible with detector domain %s.', ...
        score_source, input_domain);
end

requested_reducer = normalize_text_field(raw, 'beat_reducer', '');
if policy.uses_selected_beat_reducer
    if isempty(requested_reducer)
        requested_reducer = default_reducer(input_domain);
    end
    reducer = policy_pipeline_registry('descriptor', ...
        'beat_reducer', requested_reducer);
    if ~any(strcmp(reducer.supported_input_domains, input_domain)) || ...
            ~any(strcmp(reducer.supported_source_ids, score_source))
        error('normalize_detector_analysis_experiment_config:InvalidCombination', ...
            'Reducer %s is incompatible with %s in domain %s.', ...
            requested_reducer, score_source, input_domain);
    end
else
    if ~isempty(requested_reducer) && ...
            ~strcmp(requested_reducer, policy.owned_reducer_id)
        error(['normalize_detector_analysis_experiment_config:' ...
            'PrimitivePolicyOwnsReducer'], ...
            'Policy %s owns reducer %s and does not accept beat_reducer %s.', ...
            policy.policy_id, policy.owned_reducer_id, requested_reducer);
    end
    if ~any(strcmp(policy.supported_input_domains, input_domain)) || ...
            ~any(strcmp(policy.supported_source_ids, score_source))
        error('normalize_detector_analysis_experiment_config:InvalidCombination', ...
            'Policy %s is incompatible with %s in domain %s.', ...
            policy.policy_id, score_source, input_domain);
    end
    reducer = struct( ...
        'policy_id', policy.owned_reducer_id, ...
        'version', policy.version, ...
        'implementation_handle', policy.implementation_handle);
end

fuzzy_override = struct('detector', struct('algorithm', algorithm));
if isfield(raw, 'policy_execution')
    fuzzy_override.policy_execution = raw.policy_execution;
end
fuzzy_cfg = cinc2015_fuzzy_plus_normalize_config(fuzzy_override);
fuzzy_cfg.policy_execution = prepare_policy_execution_for_anomaly_policy( ...
    fuzzy_cfg.policy_execution, policy.policy_id);
execution_parameters = fuzzy_cfg.policy_execution;
execution_parameters.provenance = struct( ...
    'schema_version', 'policy_execution_provenance.v1', ...
    'source', 'cfg.cinc2015_fuzzy_plus.policy_execution', ...
    'config_schema_version', execution_parameters.schema_version, ...
    'config_hash', policy_provenance_hash(execution_parameters));

normalized = struct( ...
    'detector', struct('algorithm', algorithm, 'variant', variant, ...
        'input_domain', input_domain), ...
    'score_source', score_source, ...
    'beat_reducer', reducer.policy_id, ...
    'anomaly_decision_policy', policy.policy_id, ...
    'policy_execution', fuzzy_cfg.policy_execution, ...
    'execution_parameters', execution_parameters, ...
    'uses_beat_score_result', logical(policy.uses_selected_beat_reducer), ...
    'descriptor_versions', struct( ...
        'score_source', source.version, ...
        'beat_reducer', reducer.version, ...
        'anomaly_decision_policy', policy.version));
end

function validate_requested_detector(raw, algorithm, variant)
if ~isfield(raw, 'detector')
    return;
end
requested = raw.detector;
if ~isstruct(requested) || ~isscalar(requested)
    error('normalize_detector_analysis_experiment_config:InvalidDetector', ...
        'experiment_cfg.detector must be a scalar struct.');
end
unknown = setdiff(fieldnames(requested), {'algorithm', 'variant'});
if ~isempty(unknown)
    error('normalize_detector_analysis_experiment_config:UnknownDetectorField', ...
        'Unknown experiment_cfg.detector field: %s.', unknown{1});
end
if isfield(requested, 'algorithm') && ...
        ~strcmp(normalize_text(requested.algorithm, 'detector.algorithm'), algorithm)
    error('normalize_detector_analysis_experiment_config:DetectorMismatch', ...
        'Requested detector algorithm does not match the selected artifacts.');
end
if isfield(requested, 'variant') && ...
        ~strcmp(normalize_text(requested.variant, 'detector.variant'), variant)
    error('normalize_detector_analysis_experiment_config:DetectorMismatch', ...
        'Requested detector variant does not match the selected artifacts.');
end
end

function value = normalize_text_field(raw, name, default_value)
if isfield(raw, name)
    value = normalize_text(raw.(name), ['experiment_cfg.' name]);
else
    value = default_value;
end
end

function value = normalize_text(raw, path)
if ~(ischar(raw) || (isstring(raw) && isscalar(raw)))
    error('normalize_detector_analysis_experiment_config:InvalidText', ...
        '%s must be scalar text.', path);
end
value = char(lower(strtrim(string(raw))));
end

function value = require_text(s, name)
if ~isfield(s, name)
    error('normalize_detector_analysis_experiment_config:InvalidDetectorIdentity', ...
        'detector_identity.%s is required.', name);
end
value = normalize_text(s.(name), ['detector_identity.' name]);
if isempty(value)
    error('normalize_detector_analysis_experiment_config:InvalidDetectorIdentity', ...
        'detector_identity.%s must be non-empty.', name);
end
end

function value = optional_text(s, name, default_value)
if isfield(s, name)
    value = normalize_text(s.(name), ['detector_identity.' name]);
else
    value = default_value;
end
end

function reducer = default_reducer(input_domain)
if strcmp(input_domain, 'beat_samples')
    reducer = 'rlwa';
else
    reducer = 'max';
end
end
