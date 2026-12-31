function lead_type = classify_lead_type(lead_name)
% CLASSIFY_LEAD_TYPE - Determine whether a lead is ECG, PLETH, or RESP.
%
% Maps any recognized lead name to its lead type category.
% All 21 standard ECG lead names (from get_ecg_lead_names) map to "ECG".
%
% Input:
%   lead_name - (string/char) uppercase lead name (e.g. "II", "V1", "PLETH")
%
% Output:
%   lead_type - (string) "ECG", "PLETH", or "RESP"
%
% Examples:
%   classify_lead_type("II")    → "ECG"
%   classify_lead_type("V1")   → "ECG"
%   classify_lead_type("PLETH") → "PLETH"
%   classify_lead_type("RESP")  → "RESP"

lead_name = upper(string(lead_name));

if lead_name == "PLETH"
    lead_type = "PLETH";
elseif lead_name == "RESP"
    lead_type = "RESP";
else
    lead_type = "ECG";
end
end
