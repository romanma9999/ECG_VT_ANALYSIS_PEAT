classdef ecg_processing_constants
% ECG_PROCESSING_CONSTANTS - Centralized constants for ECG processing pipeline
%
% Usage:
%   const = ecg_processing_constants;
%   raw_signal = ceil(signal .* gain * const.SIGNAL_QUANTIZATION_FACTOR) / const.SIGNAL_QUANTIZATION_FACTOR;
%
% Project context:
%   - Used by the record processor for signal quantization and validation
%   - Used by lead_process for debug plotting and SDR initialization
%   - Centralizes magic numbers for maintainability

    properties (Constant)
        % Signal preprocessing
        SIGNAL_QUANTIZATION_FACTOR = 10.0;  % Signal quantization: ceil(x*G*F)/F for numerical stability

        % Multi-lead diagnostic constraints
        MAX_DIAGNOSTIC_LEADS = 2;            % Max leads for multi-lead plotting
        MIN_DIAGNOSTIC_LEADS = 1;            % Min leads for diagnostics

        % Debug configuration
        DEBUG_FIGURE_ID = 101;               % Figure number for debug plots (lead_process)

        % SDR/Anomaly detection
        SDR_PERMUTATION_SEED = 123;          % Seed for reproducible SDR permutations

        % Detector parameters (defaults, can be overridden in config)
        DEFAULT_REFRACTORY_SEC = 0.25;       % Minimum time between detected peaks (sec)
        DEFAULT_MIN_RR_SEC = 0.30;           % Minimum allowed RR interval (sec)
        DEFAULT_MAX_RR_SEC = 2.00;           % Maximum allowed RR interval (sec)
        DEFAULT_ADAPTIVE_DECAY = 0.995;      % Adaptive threshold decay rate

        % Resampling defaults
        DEFAULT_RESAMPLED_BEAT_LENGTH = 256; % Default N for beat resampling

        % Noise metric
        DEFAULT_NOISE_METRIC = 'snr_db';     % 'snr_db' or 'rms'
    end
end
