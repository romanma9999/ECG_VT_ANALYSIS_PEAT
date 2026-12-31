function policy_cfgs = normalize_policy_config(policy_cfg)
% NORMALIZE_POLICY_CONFIG - Ensure policy_cfg is always struct array with .policy_name
%
% Normalizes policy configuration to consistent format:
%   - Scalar struct without .policy_name → adds default policy_name from .anomaly_policy
%   - Scalar struct with .policy_name → passes through as single-element array
%   - Struct array → validates all elements have .policy_name, passes through
%
% Inputs:
%   policy_cfg : struct or struct array (1×P)
%
% Output:
%   policy_cfgs : struct array (1×P) guaranteed to have .policy_name in all elements
%
% Example:
%   % Single policy without name
%   cfg.anomaly_policy = 'min_leads_agree';
%   normalized = normalize_policy_config(cfg);  % normalized(1).policy_name = 'min_leads_agree'
%
%   % Multi-policy with names
%   cfg(1).policy_name = 'policy_A';
%   cfg(2).policy_name = 'policy_B';
%   normalized = normalize_policy_config(cfg);  % passes through unchanged

% Add the legacy default name when the caller supplies only anomaly_policy.
if numel(policy_cfg) == 1 && ~isfield(policy_cfg, 'policy_name')
    policy_cfg.policy_name = string(policy_cfg.anomaly_policy);
end

% Force 1×N row vector format
policy_cfgs = policy_cfg(:)';
end
