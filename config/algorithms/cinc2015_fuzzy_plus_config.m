function cfg = cinc2015_fuzzy_plus_config(action)
% CINC2015_FUZZY_PLUS_CONFIG Own canonical Fuzzy Plus configuration.
% Reference: ./specs/core/input_spec.md and ./specs/core/parameter_validation_rules.md.

if nargin < 1 || isempty(action)
    action = 'defaults';
end
action = lower(char(string(action)));
if ~ismember(action, {'defaults', 'build_defaults'})
    error('cinc2015_fuzzy_plus_config:BadAction', 'Unsupported action.');
end

% Options: am, htm. Selects exactly one detector outside the policy matrix.
cfg.detector.algorithm = 'htm';
% Options: cinc2015_fuzzy_algebra, cinc2015_logic_ml. Selects immutable F0.
cfg.f0_algorithm = 'cinc2015_fuzzy_algebra';
% Controls validation-only threshold provenance for F0_confirmed.
cfg.threshold_selection = threshold_selection_defaults();
% Controls hashed detector-to-evidence policy execution parameters.
cfg.policy_execution = policy_execution_defaults();
% Controls algorithm-neutral profile-specific evidence construction.
cfg.evidence = evidence_defaults();
% Controls algorithm-neutral conservative final-decision behavior.
cfg.final_decision = final_decision_defaults();
% Options: true, false. Emits concise Fuzzy Plus diagnostics.
cfg.debug = struct('enable', false);

if strcmp(action, 'defaults')
    cfg = validate_cinc2015_fuzzy_plus_config(cfg);
end
end

function cfg = policy_execution_defaults()
% Versioned schema for canonical policy-stage execution parameters.
cfg.schema_version = 'policy_execution_config.v1';
% Range: [0,1]. Accepts one threshold or one value per eligible lead.
cfg.beat_thresholds = 0.5;
% Options: fixed, adaptive. Selects the RLWA threshold rule.
cfg.reducer_params.rlwa.threshold_mode = 'fixed';
% Range: [0,1]. Sets the fixed RLWA primitive threshold.
cfg.reducer_params.rlwa.threshold_value = 0.5;
% Range: (0,Inf). Sets the RLWA run-length exponent.
cfg.reducer_params.rlwa.run_power = 1.0;
% Range: positive integer. Sets the CPD smoothing width.
cfg.reducer_params.cpd.conv_width = 5;
% Range: (0,Inf). Sets the CPD anomaly-magnitude exponent.
cfg.reducer_params.cpd.magnitude_power = 2.0;
% Range: [0,1]. Sets the fused beat anomaly threshold.
cfg.anomaly_decision.decision_threshold = 0.5;
% Range: positive integer. Sets the required lead agreement count.
cfg.anomaly_decision.min_agreeing_leads = 2;
% Options: uniform, custom. Selects how lead weights are resolved.
cfg.anomaly_decision.lead_weight_mode = 'uniform';
% Accepts: empty for uniform mode or one nonnegative value per eligible lead.
cfg.anomaly_decision.lead_weights = [];
% Options: RLWA, CPD. Selects primitive-to-beat fusion scoring.
cfg.anomaly_decision.fused_score_type = 'RLWA';
% Options: fixed, adaptive. Selects the fused RLWA threshold rule.
cfg.anomaly_decision.fused_score_params.rlwa.threshold_mode = 'fixed';
% Range: [0,1]. Sets the fused fixed RLWA primitive threshold.
cfg.anomaly_decision.fused_score_params.rlwa.threshold_value = 0.5;
% Range: (0,Inf). Sets the fused RLWA run-length exponent.
cfg.anomaly_decision.fused_score_params.rlwa.run_power = 1.0;
% Range: positive integer. Sets the fused CPD smoothing width.
cfg.anomaly_decision.fused_score_params.cpd.conv_width = 5;
% Range: (0,Inf). Sets the fused CPD anomaly-magnitude exponent.
cfg.anomaly_decision.fused_score_params.cpd.magnitude_power = 2.0;
% Options: max, mean, p95. Reduces non-beat primitive scores by beat.
cfg.anomaly_decision.primitive_reducer = 'max';
% Range: positive integer. Sets the SX trailing sum window.
cfg.anomaly_decision.sx_sum_window_samples = 1;
% Range: [0,Inf). Sets the SX rolling-sum decision threshold.
cfg.anomaly_decision.sx_sum_threshold = 0.5;
% Range: nonnegative integer. Sets the SX positive-run merge gap.
cfg.anomaly_decision.sx_grace_time_samples = 0;
% Range: [0,1]. Sets the minimum positive primitive ratio per beat.
cfg.anomaly_decision.sx_beat_positive_ratio = 0.5;
end

function cfg = threshold_selection_defaults()
% Range: [0,1]. Minimum validation-derived detector support required by F0_confirmed.
cfg = struct( ...
    'method', 'fixed_validation_threshold', ...
    'detector_support_threshold', 0.7, ...
    'threshold_source', 'user_supplied_validation_threshold_0p7', ...
    'split_used_for_tuning', 'validation', ...
    'validation_labels_used_for_threshold_selection', true, ...
    'held_out_labels_used_for_threshold_selection', false, ...
    'test_labels_used_for_threshold_selection', false);
end

function cfg = evidence_defaults()
% Whole-record evidence is comparison-only for F0_confirmed and F0_refined.
cfg.whole_record_detector_summary = struct( ...
    'record_aggregation', 'maximum', ...
    'record_quorum', 1);
% Canonical F0_confirmed/F0_refined evidence uses an explicit alarm-relative window.
cfg.temporal_multilead = struct( ...
    'window_end_sec', 300, ...
    'window_duration_sec', 10, ...
    'allowed_gap_sec', 0, ...
    'high_threshold', 0.5, ...
    'score_quantile', 0.95, ...
    'min_agreeing_leads', 1, ...
    'record_aggregation', 'maximum', ...
    'record_quorum', 1);
% Uses the paired saved F0 decision window; no independent window is configured.
cfg.f0_window_confirmed_beat_presence = struct();
end

function cfg = final_decision_defaults()
cfg = struct( ...
    'record_anomaly_threshold', 0.5, ...
    'false_alarm_support_threshold', 0.25, ...
    'uncertainty_margin', 0.05, ...
    'true_alarm_score', 0.85, ...
    'false_alarm_score', 0.15, ...
    'strong_vt_score', 0.75, ...
    'conservative_raise_score', 0.65);
end
