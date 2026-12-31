function detector_type = get_detector_type(lead_type)
% GET_DETECTOR_TYPE - Return the default beat detector type for a given lead type.
%
% Input:
%   lead_type - (string/char) lead type: "ECG", "PLETH", or "RESP"
%
% Output:
%   detector_type - (char) detector algorithm identifier:
%                   ECG leads:
%                     'pan_tompkins' (default, QRS detection)
%                     'hamilton'     (alternative QRS detection)
%                     'adaptive_thresh' (adaptive threshold QRS detection)
%                     'auto'         (auto-select best for ECG)
%                   PLETH:
%                     'ppg_ssf'            (default, slope sum function)
%                     'ppg_adaptive'       (adaptive method)
%                     'ppg_slope_intersect' (slope intersect method)
%                     'auto'               (auto-select best for PPG)
%                   RESP:
%                     'resp_peak_trough'   (default, peak/trough detection)
%                     'resp_zero_cross'    (zero-crossing detection)
%                     'resp_adaptive'      (adaptive method)
%                     'auto'               (auto-select best for RESP)

lead_type = upper(string(lead_type));

switch lead_type
    case "ECG"
        detector_type = 'pan_tompkins';
    case "PLETH"
        detector_type = 'ppg_ssf';
    case "RESP"
        detector_type = 'resp_peak_trough';
    otherwise
        detector_type = 'pan_tompkins';
end
end
