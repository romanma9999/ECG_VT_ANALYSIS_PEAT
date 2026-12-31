function scoring = resolve_lead_scoring(policy_cfg, lead_type)
% RESOLVE_LEAD_SCORING - Build config.scoring struct for one lead from policy_cfg.
%
% Resolves per-lead-type overrides: if beat_score_params_per_lead has a
% field matching lead_type, use it; otherwise fall back to beat_score_params.
%
% Inputs:
%   policy_cfg - (struct) record-level policy configuration from run.m
%   lead_type  - (string) "ECG", "PLETH", or "RESP"
%
% Output:
%   scoring - struct with fields:
%     .beat_score_type, .beat_score_params, .beat_anomaly_threshold,
%     .sample_anomaly_threshold

validate_policy_cfg_struct(policy_cfg);

lead_type_key = char(lead_type);
if isfield(policy_cfg.beat_score_params_per_lead, lead_type_key)
    params = policy_cfg.beat_score_params_per_lead.(lead_type_key);
else
    params = policy_cfg.beat_score_params;
end

scoring = struct(...
    'beat_score_type',           policy_cfg.beat_score_type, ...
    'beat_score_params',         params, ...
    'beat_anomaly_threshold',    policy_cfg.beat_anomaly_threshold, ...
    'sample_anomaly_threshold',  policy_cfg.sample_anomaly_threshold);
end
