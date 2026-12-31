function resolved = resolve_policy_execution_parameters(parameters, lead_count)
% RESOLVE_POLICY_EXECUTION_PARAMETERS Resolve lead-dependent hashed parameters.
% Reference: ./specs/core/input_spec.md and ./specs/core/error_handling_rules.md.
% MATLAB R2024b baseline.

required = {'schema_version', 'beat_thresholds', 'reducer_params', ...
    'anomaly_decision', 'provenance'};
if ~isstruct(parameters) || ~isscalar(parameters) || ...
        ~all(isfield(parameters, required)) || ...
        ~ismember(parameters.schema_version, ...
        {'policy_execution_config.v1', 'policy_execution_config.v2', ...
        'policy_execution_config.v3'})
    error('resolve_policy_execution_parameters:InvalidConfig', ...
        ['execution_parameters must be policy_execution_config.v1, ' ...
        'policy_execution_config.v2, or policy_execution_config.v3.']);
end
if ~(isnumeric(lead_count) && isscalar(lead_count) && isfinite(lead_count) && ...
        lead_count >= 0 && lead_count == fix(lead_count))
    error('resolve_policy_execution_parameters:InvalidLeadCount', ...
        'lead_count must be a nonnegative integer.');
end
validate_provenance(parameters);

if lead_count == 0
    beat_thresholds = [];
    lead_weights = [];
    resolution_status = 'not_required_f0_only';
else
    beat_thresholds = resolve_vector(parameters.beat_thresholds, lead_count, ...
        'beat_thresholds');
    lead_weights = resolve_lead_weights(parameters.anomaly_decision, lead_count);
    resolution_status = 'resolved';
end

policy = parameters.anomaly_decision;
score_type = lower(char(string(policy.fused_score_type)));
policy.fused_score_params = policy.fused_score_params.(score_type);
policy.lead_weights = lead_weights;
policy = rmfield(policy, 'lead_weight_mode');
if ismember(parameters.schema_version, ...
        {'policy_execution_config.v2', 'policy_execution_config.v3'})
    required_sustained = {'min_consecutive_anomalous_beats_per_lead', ...
        'min_consensus_leads', 'min_consecutive_consensus_beats'};
    if ~all(isfield(policy, required_sustained))
        error('resolve_policy_execution_parameters:InvalidConfig', ...
            'policy_execution_config.v2 lacks sustained-consensus parameters.');
    end
    if lead_count >= 2 && policy.min_consensus_leads > lead_count
        error('resolve_policy_execution_parameters:ConsensusLeadCountExceeded', ...
            'min_consensus_leads must not exceed the eligible lead count.');
    end
end

provenance = parameters.provenance;
provenance.resolution_status = resolution_status;
provenance.eligible_lead_count = double(lead_count);
provenance.resolved_beat_thresholds = beat_thresholds;
provenance.resolved_lead_weights = lead_weights;
provenance.resolved_fused_score_params = policy.fused_score_params;
provenance.resolved_parameter_hash = policy_provenance_hash(struct( ...
    'config_hash', provenance.config_hash, ...
    'eligible_lead_count', double(lead_count), ...
    'beat_thresholds', beat_thresholds, ...
    'lead_weights', lead_weights, ...
    'fused_score_params', policy.fused_score_params));

resolved = struct( ...
    'beat_thresholds', beat_thresholds, ...
    'reducer_params', parameters.reducer_params, ...
    'policy', policy, ...
    'provenance', provenance);
end

function validate_provenance(parameters)
provenance = parameters.provenance;
required = {'schema_version', 'source', 'config_schema_version', 'config_hash'};
if ~isstruct(provenance) || ~isscalar(provenance) || ...
        ~all(isfield(provenance, required)) || ...
        ~strcmp(provenance.schema_version, 'policy_execution_provenance.v1') || ...
        ~strcmp(provenance.source, 'cfg.cinc2015_fuzzy_plus.policy_execution') || ...
        ~strcmp(provenance.config_schema_version, parameters.schema_version)
    error('resolve_policy_execution_parameters:InvalidProvenance', ...
        'execution parameter provenance is incomplete or inconsistent.');
end
core = rmfield(parameters, 'provenance');
expected_hash = policy_provenance_hash(core);
if ~strcmp(provenance.config_hash, expected_hash)
    error('resolve_policy_execution_parameters:ProvenanceMismatch', ...
        'execution parameters changed after canonical hashing.');
end
end

function value = resolve_vector(raw, lead_count, field_name)
if isscalar(raw)
    value = repmat(double(raw), 1, lead_count);
elseif numel(raw) == lead_count
    value = double(raw(:).');
else
    error('resolve_policy_execution_parameters:LeadCountMismatch', ...
        '%s must be scalar or contain one value per eligible lead.', field_name);
end
end

function weights = resolve_lead_weights(decision, lead_count)
switch decision.lead_weight_mode
    case 'uniform'
        weights = ones(1, lead_count) / lead_count;
    case 'custom'
        if numel(decision.lead_weights) ~= lead_count
            error('resolve_policy_execution_parameters:LeadCountMismatch', ...
                'lead_weights must contain one value per eligible lead.');
        end
        weights = double(decision.lead_weights(:).');
        weights = weights / sum(weights);
    otherwise
        error('resolve_policy_execution_parameters:InvalidLeadWeightMode', ...
            'lead_weight_mode must be uniform or custom.');
end
end
