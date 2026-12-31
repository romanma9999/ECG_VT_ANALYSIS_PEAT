function [lowcut,highcut] = lead_filter_params(name)
% LEAD_FILTER_PARAMS - Return lead-specific band-pass cutoff frequencies.

% Lead name is already uppercase string from caller (the record processor).
% Only valid leads (ECG/PLETH/RESP) reach here due to caller filtering.
name = upper(string(name));

% Special leads with different filter parameters
if name == "RESP"
    lowcut = 0.1;
    highcut = 1.6;
elseif name == "PLETH"
    lowcut = 0.5;
    highcut = 5;
else
    % All ECG leads share the same filter parameters
    lowcut = 0.5;
    highcut = 40;
end

end
