function [beat_start_idx, beat_end_idx, r_idx, x_filt] = ecg_lead_calc_beat_idxs(x_raw, lead_name, fs, detector_type, config)
% ECG_LEAD_CALC_BEAT_IDXS
% Compute beat boundaries for ECG leads via filtering, peak detection, and segmentation.
%
% Inputs:
%   x_raw         - raw ECG signal (row/column), double
%   lead_name     - ECG lead name (V, V1-V6, I, II, III, MLII, etc.)
%   fs            - sampling frequency [Hz] > 0
%   detector_type - 'pan_tompkins' | 'hamilton' | 'adaptive_thresh'
%   config        - struct with fields:
%                   .detector.params (refractory_sec, min_rr_sec, max_rr_sec, adaptive_decay)
%                   .segment (pre_R_sec, post_R_sec)
%                   .segment_per_lead (per-lead overrides)
%                   .max_stream_lag_sec
%
% Outputs:
%   beat_start_idx - Bx1 int, beat start indices (inclusive)
%   beat_end_idx   - Bx1 int, beat end indices (inclusive)
%   r_idx          - Bx1 int, R-peak indices
%   x_filt         - filtered signal (same size/orientation as x_raw)
%
% Notes:
%   - ECG leads only (not PLETH/RESP)
%   - Returns empty arrays if no beats detected
%
% -------------------------------------------------------------------------

    % ---- Input normalization (validation done by the record processor) ----
    preserve_row = isrow(x_raw);
    x_raw = double(x_raw(:));
    n = numel(x_raw);

    % ---- 1) Filtering ----
    x_filt = lead_filter(x_raw, char(lead_name), fs);
    x_filt = x_filt(:);

    % ---- 2) Peak detection ----
    det_type = lower(string(detector_type));
    r_idx = detect_peaks_dispatch(x_filt, fs, det_type, config.detector.params);
    r_idx = unique(max(1, min(n, round(r_idx(:)')))); % row vector sorted

    % Empty case -> return empties
    if isempty(r_idx)
        beat_start_idx = zeros(0,1);
        beat_end_idx   = zeros(0,1);
        r_idx          = zeros(0,1);
        if preserve_row, x_filt = x_filt.'; end
        return;
    end

    % ---- 3) Shared ECG segment boundaries ----
    [pre_sec, post_sec] = get_lead_windows(config, lead_name);
    [beat_start_idx, beat_end_idx] = compute_ecg_segment_boundaries(...
        r_idx, n, pre_sec, post_sec, config.max_stream_lag_sec, fs);

    % Outputs
    r_idx          = r_idx(:);

    % Preserve input orientation for x_filt
    if preserve_row, x_filt = x_filt.'; end
end

% ===========================
% Per-lead windows
% ===========================
function [pre_sec, post_sec] = get_lead_windows(config, ~)
    % Look up by lead type ('ECG') since all ECG leads share the same window
    lead_type_key = 'ECG';
    if isfield(config,'segment_per_lead') && isstruct(config.segment_per_lead) && isfield(config.segment_per_lead, lead_type_key)
        s = config.segment_per_lead.(lead_type_key);
        pre_sec  = get_field_or_default(s,'pre_R_sec',  config.segment.pre_R_sec);
        post_sec = get_field_or_default(s,'post_R_sec', config.segment.post_R_sec);
    else
        pre_sec  = config.segment.pre_R_sec;
        post_sec = config.segment.post_R_sec;
    end
end

% ---- Detector dispatch (ECG only) ----
function r_idx = detect_peaks_dispatch(x_filt, fs, det_type, params)
% DETECT_PEAKS_DISPATCH - Support detect peaks dispatch within the ECG algorithm implementation.
    switch det_type
        case {'auto','pan_tompkins'}
            r_idx = det_pan_tompkins_like(x_filt, fs, params);
        case {'hamilton'}
            r_idx = det_hamilton_like(x_filt, fs, params);
        case {'adaptive_thresh'}
            r_idx = det_ecg_adaptive_thresh(x_filt, fs, params);
        otherwise
            error('Unknown ECG detector type: %s', det_type);
    end
end

% ---- ECG detectors ----
function r_idx = det_pan_tompkins_like(x, fs, p)
% DET_PAN_TOMPKINS_LIKE - Support det pan tompkins like within the ECG algorithm implementation.
    x = x(:);
    dx = [0; diff(x)];
    y  = movmean(dx.^2, max(1, round(0.10*fs)));
    r_idx = adaptive_peak_pick(y, fs, p);
end

function r_idx = det_hamilton_like(x, fs, p)
% DET_HAMILTON_LIKE - Support det hamilton like within the ECG algorithm implementation.
    x = x(:);
    d  = [0; diff(x)];
    dd = [0; diff(d)];
    y  = movmean(abs(d) + abs(dd), max(1, round(0.08*fs)));
    r_idx = adaptive_peak_pick(y, fs, p);
end

function r_idx = det_ecg_adaptive_thresh(x, fs, p)
% DET_ECG_ADAPTIVE_THRESH - Support det ecg adaptive thresh within the ECG algorithm implementation.
    x = x(:);
    y  = movmean(abs([0; diff(x)]), max(1, round(0.02*fs)));
    y  = movmean(y, max(1, round(0.06*fs)));
    r_idx = adaptive_peak_pick(y, fs, p);
end
