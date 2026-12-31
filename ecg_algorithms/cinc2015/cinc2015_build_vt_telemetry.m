function telemetry = cinc2015_build_vt_telemetry(record, criteria)
% CINC2015_BUILD_VT_TELEMETRY Normalize passive VT telemetry.
% Reference: ./specs/core/input_spec.md
% MATLAB R2024b baseline.

schema = cinc2015_vt_telemetry_schema();
if nargin < 2
    criteria = repmat(empty_criterion_row(), 0, 1);
end

record.telemetry_schema_version = char(schema.telemetry_schema_version);
record.alarm_type = char(cinc2015_normalize_alarm_type(record.alarm_type));
if ~strcmp(record.alarm_type, char(schema.supported_alarm_type))
    telemetry = struct('record', struct([]), 'criteria', struct([]));
    return;
end

record = fill_record_defaults(record, schema);
criteria = fill_criteria_defaults(criteria, record, schema);

telemetry = struct( ...
    'record', record, ...
    'criteria', criteria);
end

function record = fill_record_defaults(record, schema)
for idx = 1:numel(schema.common_fields)
    field_name = schema.common_fields{idx};
    if ~isfield(record, field_name)
        record.(field_name) = default_record_value(field_name);
    end
end
end

function value = default_record_value(field_name)
switch field_name
    case {'decision_score', 'model_sample_rate_hz'}
        value = NaN;
    case {'analysis_window_sec', 'analysis_window_samples_250hz'}
        value = [NaN NaN];
    case {'modalities_available', 'modalities_used', 'criteria_evaluated', ...
            'criteria_triggered', 'criteria_suppressed', 'fallbacks_used'}
        value = {};
    case {'channel_roles', 'selected_channels', 'channel_availability', ...
            'threshold_values', 'feature_values', 'signal_quality_flags', ...
            'invalid_or_flatline_flags', 'detected_events', ...
            'selected_policy_threshold_provenance', ...
            'selected_policy_output_summary'}
        value = struct();
    case {'selected_policy_changed_from_f0', ...
            'selected_policy_provider_readiness', ...
            'selected_policy_evidence_readiness', ...
            'selected_policy_provider_uncertainty'}
        value = false;
    otherwise
        value = '';
end
end

function criteria = fill_criteria_defaults(criteria, record, schema)
if isempty(criteria)
    criteria = repmat(empty_criterion_row(), 0, 1);
    return;
end

for row_idx = 1:numel(criteria)
    for field_idx = 1:numel(schema.criterion_row_fields)
        field_name = schema.criterion_row_fields{field_idx};
        if ~isfield(criteria(row_idx), field_name)
            criteria(row_idx).(field_name) = default_criterion_value(field_name);
        end
    end
    if is_blank_text(criteria(row_idx).record_id)
        criteria(row_idx).record_id = record.record_id;
    end
    if is_blank_text(criteria(row_idx).algorithm_key)
        criteria(row_idx).algorithm_key = record.algorithm_key;
    end
    if is_blank_text(criteria(row_idx).alarm_type)
        criteria(row_idx).alarm_type = record.alarm_type;
    end
end
end

function value = default_criterion_value(field_name)
switch field_name
    case {'threshold_value', 'measured_value'}
        value = NaN;
    case 'passed'
        value = false;
    case {'window_sec', 'plot_highlight_region_sec'}
        value = [NaN NaN];
    otherwise
        value = '';
end
end

function row = empty_criterion_row()
row = struct( ...
    'record_id', '', ...
    'algorithm_key', '', ...
    'criterion_id', '', ...
    'criterion_group', '', ...
    'alarm_type', '', ...
    'description', '', ...
    'source', '', ...
    'threshold_name', '', ...
    'threshold_value', NaN, ...
    'measured_value', NaN, ...
    'passed', false, ...
    'trigger_role', '', ...
    'window_sec', [NaN NaN], ...
    'channel', '', ...
    'plot_highlight_region_sec', [NaN NaN]);
end

function tf = is_blank_text(value)
if isempty(value)
    tf = true;
    return;
end
if ischar(value) || isstring(value)
    tf = all(strlength(strip(string(value))) == 0);
else
    tf = false;
end
end
