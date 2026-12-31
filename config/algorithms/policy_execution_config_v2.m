function cfg = policy_execution_config_v2(base)
% POLICY_EXECUTION_CONFIG_V2 Add sustained-consensus parameters to v1.
% Reference: ./specs/core/parameter_validation_rules.md.

if nargin < 1 || isempty(base)
    defaults = cinc2015_fuzzy_plus_config('build_defaults');
    base = defaults.policy_execution;
end
if ~isstruct(base) || ~isscalar(base) || ~isfield(base, 'schema_version') || ...
        ~ismember(char(string(base.schema_version)), ...
        {'policy_execution_config.v1', 'policy_execution_config.v2'})
    error('policy_execution_config_v2:InvalidConfig', ...
        'base must be policy_execution_config.v1 or policy_execution_config.v2.');
end

cfg = base;
cfg.schema_version = 'policy_execution_config.v2';
decision = cfg.anomaly_decision;
if ~isfield(decision, 'min_consecutive_anomalous_beats_per_lead')
    decision.min_consecutive_anomalous_beats_per_lead = 4;
end
if ~isfield(decision, 'min_consensus_leads')
    decision.min_consensus_leads = 2;
end
if ~isfield(decision, 'min_consecutive_consensus_beats')
    decision.min_consecutive_consensus_beats = 4;
end
cfg.anomaly_decision = decision;
end
