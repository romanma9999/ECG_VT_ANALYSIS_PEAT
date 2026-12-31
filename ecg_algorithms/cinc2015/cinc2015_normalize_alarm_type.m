function alarm_type = cinc2015_normalize_alarm_type(raw_alarm_type)
% CINC2015_NORMALIZE_ALARM_TYPE Normalize Challenge 2015 alarm type text.
% Reference: ./specs/core/input_spec.md
% MATLAB R2024b baseline.

if ~(ischar(raw_alarm_type) || (isstring(raw_alarm_type) && isscalar(raw_alarm_type)))
    error('cinc2015_normalize_alarm_type:InvalidAlarmType', ...
        'alarm_type must be a non-empty character vector or string scalar.');
end

text = upper(strtrim(string(raw_alarm_type)));
if strlength(text) == 0
    error('cinc2015_normalize_alarm_type:InvalidAlarmType', ...
        'alarm_type must be a non-empty character vector or string scalar.');
end

token = regexprep(char(text), '[^A-Z0-9]+', '_');
token = regexprep(token, '_+', '_');
token = regexprep(token, '^_|_$', '');

switch token
    case 'ASYSTOLE'
        alarm_type = "ASYSTOLE";
    case {'BRADYCARDIA', 'EXTREME_BRADYCARDIA', 'BRADY'}
        alarm_type = "BRADYCARDIA";
    case {'TACHYCARDIA', 'EXTREME_TACHYCARDIA', 'TACHY'}
        alarm_type = "TACHYCARDIA";
    case {'VENTRICULAR_TACHYCARDIA', 'VT', 'VTA'}
        alarm_type = "VENTRICULAR_TACHYCARDIA";
    case {'VENTRICULAR_FLUTTER_FIB', 'VENTRICULAR_FLUTTER_FIBRILLATION', ...
            'VENTRICULAR_FIBRILLATION', 'VF', 'VFB', 'VFLUTTER_FIB'}
        alarm_type = "VENTRICULAR_FLUTTER_FIB";
    otherwise
        error('cinc2015_normalize_alarm_type:UnsupportedAlarmType', ...
            'Unsupported Challenge 2015 alarm_type: %s.', char(string(raw_alarm_type)));
end
end
