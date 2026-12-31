function cfg = validate_common_cfg_config(cfg)
% VALIDATE_COMMON_CFG_CONFIG Validate only shared policy ranges and enums.
% Reference: ./specs/core/parameter_validation_rules.md

assert_unit_range(cfg.beat_anomaly_threshold, 'beat_anomaly_threshold');
assert_unit_range(cfg.sample_anomaly_threshold, 'sample_anomaly_threshold');
assert_unit_range(cfg.fused_score_params.threshold_value, ...
    'fused_score_params.threshold_value');
assert_unit_range(cfg.beat_score_params.threshold_value, ...
    'beat_score_params.threshold_value');
assert_unit_range(cfg.sx_sum_threshold, 'sx_sum_threshold');
assert_unit_range(cfg.sx_beat_positive_ratio, 'sx_beat_positive_ratio');
end

function assert_unit_range(value, name)
if value < 0 || value > 1
    error('common_cfg:BadThreshold', '%s must be in [0,1].', name);
end
end
