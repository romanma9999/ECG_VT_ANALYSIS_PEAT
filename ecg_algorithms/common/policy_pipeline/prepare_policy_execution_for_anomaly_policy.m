function parameters = prepare_policy_execution_for_anomaly_policy(parameters, policy_ids)
% PREPARE_POLICY_EXECUTION_FOR_ANOMALY_POLICY Upgrade v1 only when required.
% Reference: ./specs/core/parameter_validation_rules.md.

if ischar(policy_ids) || (isstring(policy_ids) && isscalar(policy_ids))
    policy_ids = {char(string(policy_ids))};
elseif isstring(policy_ids)
    policy_ids = cellstr(policy_ids(:).');
end
if ~iscell(policy_ids)
    error('prepare_policy_execution_for_anomaly_policy:InvalidPolicyIds', ...
        'policy_ids must be scalar text or a text list.');
end
requires_v2 = any(strcmp(policy_ids, 'sustained_multilead_consensus'));
schema = char(string(parameters.schema_version));
if requires_v2 && strcmp(schema, 'policy_execution_config.v1')
    parameters = policy_execution_config_v2(parameters);
elseif requires_v2 && ~strcmp(schema, 'policy_execution_config.v2')
    if ~strcmp(schema, 'policy_execution_config.v3')
        error('prepare_policy_execution_for_anomaly_policy:InvalidConfig', ...
            ['sustained_multilead_consensus requires ' ...
            'policy_execution_config.v2 or policy_execution_config.v3.']);
    end
end
end
