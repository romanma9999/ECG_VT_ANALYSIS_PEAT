function out = shared(action, varargin)
% SHARED Canonical owner for cross-algorithm parameters.
% Reference: ./specs/core/parameter_validation_rules.md

if nargin < 1 || isempty(action)
    action = 'describe';
end

switch lower(char(string(action)))
    case 'describe'
        defaults = build_shared_defaults();
        out = descriptor(validate_shared_config(defaults));
    case 'normalize'
        out = normalize_shared_config(varargin{1}, build_shared_defaults());
    case {'defaults', 'policy_defaults'}
        out = validate_common_cfg_config(build_policy_defaults(varargin{:}));
    case 'build_policy_defaults'
        % Internal composition path; the enclosing public normalizer validates once.
        out = build_policy_defaults(varargin{:});
    case 'learning_gate_defaults'
        out = validate_learning_gate_config(build_learning_gate_defaults());
    case 'validate_learning_gate'
        out = normalize_learning_gate(varargin{1}, build_learning_gate_defaults());
        out = validate_learning_gate_config(out);
    otherwise
        error('shared:BadAction', 'Unsupported shared action.');
end
end

function cfg = build_shared_defaults()
% Range: [0,1]. Sets the shared record anomaly threshold.
cfg.threshold = 0.6;
% Controls shared preprocessing-based learning eligibility.
cfg.learning_gate = build_learning_gate_defaults();
end

function cfg = build_policy_defaults(threshold)
if nargin < 1 || isempty(threshold)
    threshold = 0.6;
end

rlwa = struct('threshold_mode', 'fixed', 'threshold_value', 0.7, 'run_power', 1.0);
cfg = struct('anomaly_policy', 'min_leads_agree', 'min_agreeing_leads', 2, ...
    'lead_weight_mode', 'uniform', 'fused_score_type', 'RLWA', ...
    'fused_score_params', rlwa, 'beat_score_type', 'RLWA', ...
    'beat_score_params', rlwa, ...
    'beat_score_params_per_lead', struct('ECG', rlwa, 'PLETH', rlwa, 'RESP', rlwa), ...
    'beat_anomaly_threshold', double(threshold), 'sample_anomaly_threshold', 0.6, ...
    'sx_sum_window_samples', 12, ...
    'sx_sum_threshold', 0.7, 'sx_grace_time_samples', 0, ...
    'sx_beat_mapping_mode', 'proportion', 'sx_beat_positive_ratio', 0.03);
end

function cfg = build_learning_gate_defaults()
% Options: true, false. Enables preprocessing-based learning eligibility.
cfg.enabled = false;
% Range: [0,1]. Sets the beat-noise learning threshold.
cfg.beat_noise_score_threshold = 0.0;
% Options: <, <=, >, >=. Compares beat-noise scores to the threshold.
cfg.beat_noise_score_comparator = '>=';
% Range: [0,1]. Sets the baseline-wander learning threshold.
cfg.baseline_wander_score_threshold = 0.20;
% Options: <, <=, >, >=. Compares baseline-wander scores to the threshold.
cfg.baseline_wander_score_comparator = '<=';
% Range: [0,1]. Sets the anomaly-learning update threshold.
cfg.anomaly_update_threshold = 1.0;
% Options: <, <=, >, >=. Compares anomaly scores to the update threshold.
cfg.anomaly_update_comparator = '<';
end

function cfg = normalize_shared_config(cfg, defaults)
fields = fieldnames(cfg);
for idx = 1:numel(fields)
    defaults.(fields{idx}) = cfg.(fields{idx});
end
cfg = defaults;
cfg.learning_gate = normalize_learning_gate(cfg.learning_gate, build_learning_gate_defaults());
end

function cfg = normalize_learning_gate(cfg, defaults)
fields = fieldnames(cfg);
for idx = 1:numel(fields)
    defaults.(fields{idx}) = cfg.(fields{idx});
end
cfg = defaults;
cfg.beat_noise_score_comparator = char(string(cfg.beat_noise_score_comparator));
cfg.baseline_wander_score_comparator = char(string(cfg.baseline_wander_score_comparator));
cfg.anomaly_update_comparator = char(string(cfg.anomaly_update_comparator));
end

function d = descriptor(defaults)
d = struct('name', 'shared', 'version', '1.0.0', 'implementation', @shared, ...
    'default_params', defaults, ...
    'normalize_params', @(value) normalize_shared_config(value, defaults), ...
    'validate_params', @validate_shared_config, ...
    'capabilities', {{'configuration'}}, ...
    'description', 'Cross-algorithm research parameters.', ...
    'docs', struct('schema', 'ecg_algorithm_config.v1', ...
        'parameters', {{'threshold', 'learning_gate'}}), ...
    'safety_class', 'baseline_preserving');
end
