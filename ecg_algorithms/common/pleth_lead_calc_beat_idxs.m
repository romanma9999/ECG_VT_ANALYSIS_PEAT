function [beat_start_idx, beat_end_idx, r_idx, x_filt] = pleth_lead_calc_beat_idxs(x_raw, lead_name, fs, detector_type, config)
% PLETH_LEAD_CALC_BEAT_IDXS
% Compute beat boundaries for PLETH (photoplethysmography) signals.
%
% Inputs:
%   x_raw         - raw PLETH signal (row/column), double
%   lead_name     - 'PLETH'
%   fs            - sampling frequency [Hz] > 0
%   detector_type - 'ppg_ssf' | 'ppg_adaptive' | 'ppg_slope_intersect'
%   config        - struct with fields:
%                   .detector.params (refractory_sec, min_rr_sec, max_rr_sec, adaptive_decay)
%                   .segment (pre_R_sec, post_R_sec)
%                   .segment_per_lead.PLETH
%                   .max_stream_lag_sec
%
% Outputs:
%   beat_start_idx - Bx1 int, beat start indices (inclusive)
%   beat_end_idx   - Bx1 int, beat end indices (inclusive)
%   r_idx          - Bx1 int, peak indices
%   x_filt         - filtered signal (same size/orientation as x_raw)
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

    % Empty case
    if isempty(r_idx)
        beat_start_idx = zeros(0,1);
        beat_end_idx   = zeros(0,1);
        r_idx          = zeros(0,1);
        if preserve_row, x_filt = x_filt.'; end
        return;
    end

    % ---- 3) Segment boundaries ----
    [pre_sec, post_sec] = get_lead_windows(config);
    [beat_start_idx, beat_end_idx] = compute_segment_boundaries(...
        r_idx, n, pre_sec, post_sec, config.max_stream_lag_sec, fs);

    % Outputs
    r_idx          = r_idx(:);

    if preserve_row, x_filt = x_filt.'; end
end

% ===========================
% Per-lead windows
% ===========================
function [pre_sec, post_sec] = get_lead_windows(config)
% GET_LEAD_WINDOWS - Return lead windows used by ECG algorithm processing.
    if isfield(config,'segment_per_lead') && isstruct(config.segment_per_lead) && isfield(config.segment_per_lead, 'PLETH')
        s = config.segment_per_lead.PLETH;
        pre_sec  = get_field_or_default(s,'pre_R_sec',  config.segment.pre_R_sec);
        post_sec = get_field_or_default(s,'post_R_sec', config.segment.post_R_sec);
    else
        pre_sec  = config.segment.pre_R_sec;
        post_sec = config.segment.post_R_sec;
    end
end

% ---- Detector dispatch (PLETH only) ----
function r_idx = detect_peaks_dispatch(x_filt, fs, det_type, params)
% DETECT_PEAKS_DISPATCH - Support detect peaks dispatch within the ECG algorithm implementation.
    switch det_type
        case {'auto','ppg_ssf'}
            r_idx = det_ppg_ssf(x_filt, fs, params);
        case {'ppg_adaptive'}
            r_idx = det_ppg_adaptive(x_filt, fs, params);
        case {'ppg_slope_intersect'}
            r_idx = det_ppg_slope_intersect(x_filt, fs, params);
        otherwise
            error('Unknown PLETH detector type: %s', det_type);
    end
end

% ---- PLETH detectors ----
function r_idx = det_ppg_ssf(x, fs, p)
% DET_PPG_SSF - Support det ppg ssf within the ECG algorithm implementation.
    x  = x(:);
    dx = [0; diff(x)];
    w  = max(1, round(0.15*fs));
    ssf = filter(ones(w,1), 1, max(dx,0));
    ssf = movmean(ssf, max(1, round(0.05*fs)));
    r_idx = adaptive_peak_pick(ssf, fs, p);
end

function r_idx = det_ppg_adaptive(x, fs, p)
% DET_PPG_ADAPTIVE - Support det ppg adaptive within the ECG algorithm implementation.
    x  = x(:);
    y  = movmean(max([0; diff(x)],0), max(1, round(0.04*fs)));
    y  = movmean(y, max(1, round(0.06*fs)));
    r_idx = adaptive_peak_pick(y, fs, p);
end

function r_idx = det_ppg_slope_intersect(x, fs, p)
% DET_PPG_SLOPE_INTERSECT - Support det ppg slope intersect within the ECG algorithm implementation.
    x   = x(:);
    dx  = [0; diff(x)];
    up  = max(dx,0);
    slow = movmean(up, max(1, round(0.08*fs)));
    fast = movmean(up, max(1, round(0.02*fs)));
    y    = max(fast - slow, 0);
    r_idx = adaptive_peak_pick(y, fs, p);
end
