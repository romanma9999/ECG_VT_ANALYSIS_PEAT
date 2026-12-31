function [beat_start, beat_end, r_idx] = compute_beat_boundaries(...
    lead_signal, lead_name, lead_type, fs, config)
% COMPUTE_BEAT_BOUNDARIES - Dispatch to the appropriate beat detector.
%
% Inputs:
%   lead_signal - raw signal for one lead (column vector)
%   lead_name   - uppercase string lead name
%   lead_type   - "ECG", "PLETH", or "RESP"
%   fs          - sampling frequency (Hz)
%   config      - lead configuration struct from lead_init_config
%
% Outputs:
%   beat_start - Bx1 beat start indices
%   beat_end   - Bx1 beat end indices
%   r_idx      - Bx1 R-peak / fiducial indices

% Dispatch directly; lead_type is guaranteed to be ECG/PLETH/RESP.
% by classify_lead_type (called in the record processor via lead_init_config).
type_key = char(lead_type);

DETECTOR_MAP = struct( ...
    'ECG',   'pan_tompkins', ...
    'PLETH', 'ppg_ssf', ...
    'RESP',  'resp_peak_trough');

CALC_FN_MAP = struct( ...
    'ECG',   @ecg_lead_calc_beat_idxs, ...
    'PLETH', @pleth_lead_calc_beat_idxs, ...
    'RESP',  @resp_lead_calc_beat_idxs);

detector_type = DETECTOR_MAP.(type_key);
calc_fn       = CALC_FN_MAP.(type_key);
[beat_start, beat_end, r_idx, ~] = calc_fn(...
    lead_signal, lead_name, fs, detector_type, config);
end
