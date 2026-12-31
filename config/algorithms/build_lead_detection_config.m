function config = build_lead_detection_config(lead_name)
% BUILD_LEAD_DETECTION_CONFIG - Lightweight shared beat-detection config.
% Reference: ./specs/core/input_spec.md and ./specs/core/parameter_validation_rules.md.

const = ecg_processing_constants;

config = struct();
config.lead_name = lead_name;
config.lead_type = classify_lead_type(lead_name);

config.detector = struct();
config.detector.type = get_detector_type(config.lead_type);
config.detector.params = struct( ...
    'refractory_sec', const.DEFAULT_REFRACTORY_SEC, ...
    'min_rr_sec', const.DEFAULT_MIN_RR_SEC, ...
    'max_rr_sec', const.DEFAULT_MAX_RR_SEC, ...
    'adaptive_decay', const.DEFAULT_ADAPTIVE_DECAY, ...
    'peak_prominence', []);

config.segment = struct('pre_R_sec', 0.25, 'post_R_sec', 0.45);
config.segment_per_lead = struct();
config.segment_per_lead.PLETH = struct('pre_R_sec', 0.35, 'post_R_sec', 0.80);
config.segment_per_lead.RESP = struct('pre_R_sec', 0.50, 'post_R_sec', 1.50);
config.max_stream_lag_sec = 2.0;
end
