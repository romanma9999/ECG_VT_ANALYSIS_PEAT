function validate_policy_cfg_struct(policy_cfg)
% VALIDATE_POLICY_CFG_STRUCT Validate canonical policy ranges and enums.
% Configuration validation is intentionally limited by parameter_validation_rules.md.
allowed_policies = ["min_leads_agree", "weighted_mean", "min_sample_then_score", "SX_policy"];
allowed_sx_mapping_modes = ["proportion", "any_sample"];

for p = 1:numel(policy_cfg)
    policy_name = string(policy_cfg(p).anomaly_policy);
    if ~ismember(policy_name, allowed_policies)
        error('ECG_CFG:InvalidAnomalyPolicy', ...
            'policy_cfg(%d).anomaly_policy must be one of: %s', ...
            p, strjoin(cellstr(allowed_policies), ', '));
    end

    if policy_cfg(p).beat_anomaly_threshold < 0 || policy_cfg(p).beat_anomaly_threshold > 1
        error('ECG_CFG:InvalidBeatThreshold', ...
            'policy_cfg(%d).beat_anomaly_threshold must be in [0,1].', p);
    end

    if policy_cfg(p).sample_anomaly_threshold < 0 || policy_cfg(p).sample_anomaly_threshold > 1
        error('ECG_CFG:InvalidSampleThreshold', ...
            'policy_cfg(%d).sample_anomaly_threshold must be in [0,1].', p);
    end

    if policy_cfg(p).sx_sum_window_samples < 1
        error('ECG_CFG:InvalidSxSumWindowSamples', ...
            'policy_cfg(%d).sx_sum_window_samples must be at least 1.', p);
    end

    if policy_cfg(p).sx_sum_threshold < 0
        error('ECG_CFG:InvalidSxSumThreshold', ...
            'policy_cfg(%d).sx_sum_threshold must be >= 0.', p);
    end

    if policy_cfg(p).sx_grace_time_samples < 0
        error('ECG_CFG:InvalidSxGraceTimeSamples', ...
            'policy_cfg(%d).sx_grace_time_samples must be >= 0.', p);
    end

    sx_mapping_mode = string(policy_cfg(p).sx_beat_mapping_mode);
    if ~ismember(sx_mapping_mode, allowed_sx_mapping_modes)
        error('ECG_CFG:InvalidSxBeatMappingMode', ...
            'policy_cfg(%d).sx_beat_mapping_mode must be one of: %s', ...
            p, strjoin(cellstr(allowed_sx_mapping_modes), ', '));
    end

    if policy_cfg(p).sx_beat_positive_ratio < 0 || policy_cfg(p).sx_beat_positive_ratio > 1
        error('ECG_CFG:InvalidSxBeatPositiveRatio', ...
            'policy_cfg(%d).sx_beat_positive_ratio must be in [0,1].', p);
    end
end
end
