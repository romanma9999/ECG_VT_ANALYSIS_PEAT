function ecg_leads = get_ecg_lead_names()
% GET_ECG_LEAD_NAMES
% Returns the canonical list of ECG lead names supported by the analysis pipeline.
%
% Outputs:
%   ecg_leads - (string array) List of ECG lead names in uppercase
%
% Notes:
%   - Used by lead_filter_params and the record processor for consistent lead validation
%   - Excludes PLETH and RESP which have separate filter parameters
%


ecg_leads = ["V","V1","V2","V3","V4","V5","V6", ...
             "I","II","III","MLII","MLIII", ...
             "ECG","ECG1","ECG2","ECG3", ...
             "MV2","ML2","E-S","A-S","A-I"];

end
