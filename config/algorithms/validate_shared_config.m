function cfg = validate_shared_config(cfg)
% VALIDATE_SHARED_CONFIG Validate only shared parameter ranges and enums.
% Reference: ./specs/core/parameter_validation_rules.md

if cfg.threshold < 0 || cfg.threshold > 1
    error('shared:BadThreshold', 'threshold must be in [0,1].');
end
cfg.learning_gate = validate_learning_gate_config(cfg.learning_gate);
end
