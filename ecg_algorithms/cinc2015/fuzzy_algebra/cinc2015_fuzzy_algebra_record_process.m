function record_output = cinc2015_fuzzy_algebra_record_process(record_input)
% CINC2015_FUZZY_ALGEBRA_RECORD_PROCESS Ported Challenge 2015 fuzzy rules.
% Reference: ./specs/core/input_spec.md
% MATLAB R2024b baseline.
%
% Pipeline-native adapter for the Plesinger/Klimes/Halamek/Jurak Challenge
% 2015 entry. The original GPL MATLAB helper functions are vendored in this
% folder; this boundary validates the canonical record_input contract, maps
% repository channel metadata to the original ECG/ABP/PLETH rule path, and
% emits canonical record-decision diagnostics.

validate_record_input(record_input);

Fs = double(record_input.Fs);
signal = double(record_input.signal);
record_context = record_input.record_decision_context;
alarm_type = char(string(record_context.alarm_type));
alarm_onset_sec = get_numeric_field(record_context, 'alarm_onset_sec', 300);
window_start_sample = get_numeric_field(record_input, 'window_start_sample', 1);
mode_info = cinc2015_resolve_mode_info(record_input);
[signal, mode_window] = cinc2015_apply_mode_window(signal, Fs, ...
    alarm_onset_sec, window_start_sample, mode_info);
mode_window.fa_window_sec = get_numeric_field(record_context,'fa_window_sec',10);
signal_names = signal_descriptions(record_input.siginfo, size(signal, 2));

[model_signal, model_Fs, resample_note] = resample_for_original_model(signal, Fs);
model_signal = ensure_original_window_length(model_signal, model_Fs);
description = cellstr(signal_names);

try
    [predicted_true, trigger, original] = run_original_fuzzy_algebra( ...
        model_signal, description, alarm_type, mode_window, model_Fs);
    status = 'ok';
    failure_reason = '';
catch ME
    predicted_true = false;
    trigger = 'original_fuzzy_algebra_execution_failed';
    status = 'failed';
    failure_reason = sprintf('%s: %s', ME.identifier, ME.message);
    original = empty_original_summary(model_signal, description, alarm_type);
end

features = summarize_original_features(original, description);
decision = build_decision(predicted_true, status, failure_reason, trigger, ...
    features, record_context, alarm_type, resample_note);
decision = cinc2015_attach_mode_metadata(decision, mode_info, mode_window);
lead_rows = build_lead_diagnostics(features, record_context, decision);
vt_telemetry = build_fuzzy_vt_telemetry(alarm_type, record_context, ...
    decision, features);
fuzzy_algebra_detail = build_fuzzy_algebra_detail(features.original);

alarm_sample_local = resolve_alarm_sample(size(signal, 1), Fs, alarm_onset_sec, ...
    window_start_sample);
[beat_start, beat_end] = compatibility_alarm_interval(size(signal, 1), Fs, ...
    alarm_sample_local);

record_output = struct( ...
    'beat_start', beat_start, ...
    'beat_end', beat_end, ...
    'per_policy_results', struct( ...
        'policy_name', "cinc2015_fuzzy_algebra_record_decision", ...
        'per_beat_anomaly', decision.decision_score), ...
    'cinc2015_record_decision', decision, ...
    'cinc2015_lead_diagnostics', lead_rows, ...
    'cinc2015_fuzzy_algebra_detail', fuzzy_algebra_detail, ...
    'cinc2015_vt_telemetry', vt_telemetry);
end

function validate_record_input(record_input)
if ~isstruct(record_input) || ~isscalar(record_input)
    error('cinc2015_fuzzy_algebra_record_process:InvalidInput', ...
        'record_input must be a scalar struct. See ./specs/core/input_spec.md.');
end
required = {'signal', 'Fs', 'siginfo', 'record_decision_context'};
missing = required(~isfield(record_input, required));
if ~isempty(missing)
    error('cinc2015_fuzzy_algebra_record_process:MissingField', ...
        'record_input is missing fields: %s. See ./specs/core/input_spec.md.', strjoin(missing, ', '));
end
if ~(isnumeric(record_input.signal) && ismatrix(record_input.signal) && ...
        ~isempty(record_input.signal))
    error('cinc2015_fuzzy_algebra_record_process:InvalidSignal', ...
        'record_input.signal must be a non-empty numeric matrix.');
end
if ~(isnumeric(record_input.Fs) && isscalar(record_input.Fs) && ...
        isfinite(record_input.Fs) && record_input.Fs > 0)
    error('cinc2015_fuzzy_algebra_record_process:InvalidFs', ...
        'record_input.Fs must be a positive scalar.');
end
if ~isstruct(record_input.record_decision_context) || ...
        ~isfield(record_input.record_decision_context, 'alarm_type')
    error('cinc2015_fuzzy_algebra_record_process:InvalidDecisionContext', ...
        'record_decision_context.alarm_type is required before CINC2015 processing.');
end
end

function text = normalize_lead_text(value)
text = upper(regexprep(char(string(value)), '[^A-Z0-9]', ''));
end

function names = signal_descriptions(siginfo, n_channels)
names = strings(1, n_channels);
for idx = 1:n_channels
    if idx <= numel(siginfo) && isfield(siginfo(idx), 'Description') && ...
            strlength(string(siginfo(idx).Description)) > 0
        names(idx) = upper(strtrim(string(siginfo(idx).Description)));
    else
        names(idx) = "CH" + string(idx);
    end
end
end

function [model_signal, model_Fs, resample_note] = resample_for_original_model(signal, Fs)
target_Fs = 250;
model_Fs = target_Fs;
if abs(Fs - target_Fs) < 1e-9
    model_signal = signal;
    resample_note = 'native_250hz';
    return;
end

[p, q] = rat(target_Fs / Fs, 1e-12);
try
    model_signal = resample(signal, p, q);
catch ME
    error('cinc2015_fuzzy_algebra_record_process:ResampleFailed', ...
        'Failed to resample CINC2015 fuzzy/algebra input to 250 Hz: %s', ME.message);
end
target_samples = max(1, round(size(signal, 1) * target_Fs / Fs));
model_signal = align_model_length(model_signal, target_samples);
resample_note = sprintf('resampled_%g_to_%d_hz', Fs, target_Fs);
end

function signal = align_model_length(signal, target_samples)
current_samples = size(signal, 1);
if current_samples > target_samples
    signal = signal(1:target_samples, :);
elseif current_samples < target_samples
    signal = [signal; repmat(signal(end, :), target_samples - current_samples, 1)];
end
end

function signal = ensure_original_window_length(signal, Fs)
required_samples = round(300 * Fs);
if size(signal, 1) >= required_samples
    return;
end
signal = [signal; repmat(signal(end, :), required_samples - size(signal, 1), 1)];
end

function [predicted_true, trigger, original] = run_original_fuzzy_algebra( ...
        signal, description, alarm_type, mode_window, Fs)
alarm_type = original_alarm_name(alarm_type);
[start_sample, end_sample] = resolve_original_analysis_window( ...
    signal, Fs, alarm_type, mode_window);

switch alarm_type
    case 'Ventricular_Tachycardia'
        invalids = detectInvalidAreas_105(signal, description);
    otherwise
        error('cinc2015_fuzzy_algebra_record_process:UnsupportedAlarmType', ...
            'Unsupported Challenge 2015 alarm_type: %s.', alarm_type);
end

signal(isnan(signal)) = 0;
num_channels = size(signal, 2);
chan_results = repmat(empty_channel_result(), 1, num_channels);
channel_roles = strings(1, num_channels);

for idx = 1:num_channels
    channel_slice = signal(start_sample:end_sample, idx);
    invalid_slice = invalids(start_sample:end_sample, idx);
    if isECGChannel(description(idx))
        channel_roles(idx) = "ECG";
        chan_results(idx) = run_ecg_channel(channel_slice, invalid_slice, alarm_type);
    elseif isBPChannel(description(idx))
        channel_roles(idx) = "ABP";
        chan_results(idx) = run_abp_channel(channel_slice, invalid_slice, alarm_type);
    elseif isPLETHChannel(description(idx))
        channel_roles(idx) = "PLETH";
        chan_results(idx) = run_pleth_channel(channel_slice, invalid_slice, alarm_type);
    elseif isRESPChannel(description(idx))
        channel_roles(idx) = "RESP";
    else
        channel_roles(idx) = "UNKNOWN";
    end
end

predicted_true = true;
trigger = 'default_true_alarm';
pre_vt_regular_activity = struct([]);
for idx = 1:num_channels
    invalid_slice = invalids(start_sample:end_sample, idx);
    if strcmp(alarm_type, 'Ventricular_Tachycardia')
        [regular_activity, regular_detail] = isRegularActivity_105( ...
            chan_results(idx).rr, invalid_slice);
        regular_detail.channel_index = idx;
        regular_detail.channel = char(string(description(idx)));
        pre_vt_regular_activity = append_regular_activity( ...
            pre_vt_regular_activity, regular_detail);
        if regular_activity
            predicted_true = false;
            trigger = 'regular_activity_false_alarm_guard_105';
            break;
        end
    end
end

local_signal = signal(start_sample:end_sample, :);
local_invalids = invalids(start_sample:end_sample, :);
vt_detail = struct();
if strcmp(alarm_type, 'Ventricular_Tachycardia')
    [vt_specific_true, vt_detail] = testVentTachycardia_105( ...
        chan_results, local_signal, local_invalids, description, ...
        struct('regular_activity_policy', 'observe_only'));
    vt_detail.regular_activity = append_regular_activity( ...
        pre_vt_regular_activity, vt_detail.regular_activity);
    f0_predicted_true = compute_f0_vt_prediction( ...
        pre_vt_regular_activity, chan_results, local_signal, ...
        local_invalids, description);
    predicted_true = logical(f0_predicted_true);
    if predicted_true
        trigger = 'ventricular_tachycardia_group2_hr_gt_95bpm_or_abp_guard';
    else
        trigger = 'regular_activity_false_alarm_guard_105';
    end
    vt_detail.f0_decision_state = build_f0_vt_decision_state( ...
        f0_predicted_true, vt_specific_true, true, trigger, ...
        vt_detail.regular_activity);
    vt_detail.vt_specific_predicted_true_alarm = logical(vt_specific_true);
end

[vt_detail, f0_decision_state] = ensure_vt_f0_detail(alarm_type, ...
    vt_detail, pre_vt_regular_activity, predicted_true, trigger);

original = struct( ...
    'alarm_type_original', alarm_type, ...
    'start_sample_250hz', start_sample, ...
    'end_sample_250hz', end_sample, ...
    'cinc2015_mode', char(string(mode_window.cinc2015_mode)), ...
    'invalids', invalids(start_sample:end_sample, :), ...
    'chan_results', chan_results, ...
    'channel_roles', channel_roles, ...
    'f0_decision_state', f0_decision_state, ...
    'vt_detail', vt_detail);
end

function rows = append_regular_activity(rows, new_rows)
if isempty(new_rows)
    return;
end
if isempty(rows)
    rows = new_rows;
else
    rows = [rows, new_rows]; %#ok<AGROW>
end
end

function predicted_true = compute_f0_vt_prediction(pre_vt_regular_activity, ...
        chan_results, local_signal, local_invalids, description)
if any_regular_activity_passed(pre_vt_regular_activity)
    predicted_true = false;
    return;
end
predicted_true = logical(testVentTachycardia_105( ...
    chan_results, local_signal, local_invalids, description));
end

function [vt_detail, f0_state] = ensure_vt_f0_detail(alarm_type, vt_detail, ...
        regular_rows, f0_predicted_true, f0_trigger)
f0_state = struct();
if ~strcmp(alarm_type, 'Ventricular_Tachycardia')
    return;
end
if ~isstruct(vt_detail) || isempty(vt_detail)
    vt_detail = struct();
end
if ~isfield(vt_detail, 'regular_activity')
    vt_detail.regular_activity = regular_rows;
end
if isfield(vt_detail, 'f0_decision_state') && ...
        isstruct(vt_detail.f0_decision_state)
    f0_state = vt_detail.f0_decision_state;
    return;
end
f0_state = build_f0_vt_decision_state(f0_predicted_true, false, false, ...
    f0_trigger, vt_detail.regular_activity);
vt_detail.f0_decision_state = f0_state;
vt_detail.vt_specific_predicted_true_alarm = false;
end

function state = build_f0_vt_decision_state(f0_predicted_true, ...
        vt_specific_predicted_true, vt_specific_available, trigger, regular_rows)
state = struct( ...
    'schema_version', 'cinc2015_fuzzy_algebra_f0_decision_state.v1', ...
    'decision_policy', 'F0', ...
    'predicted_true_alarm', logical(f0_predicted_true), ...
    'vt_specific_predicted_true_alarm', logical(vt_specific_predicted_true), ...
    'vt_specific_available', logical(vt_specific_available), ...
    'decision_score', ternary(logical(f0_predicted_true), 0.85, 0.15), ...
    'decision_source', ...
        'ported_plesinger_klimes_halamek_jurak_2015_fuzzy_algebra_original_rules', ...
    'decision_applied_from', 'F0', ...
    'decision_rule_triggered', char(string(trigger)), ...
    'regular_activity_guard_passed', any_regular_activity_passed(regular_rows), ...
    'regular_activity_row_count', numel(regular_rows), ...
    'schema_reference', './specs/core/input_spec.md');
end

function tf = any_regular_activity_passed(rows)
tf = false;
for idx = 1:numel(rows)
    if isfield(rows(idx), 'passed') && logical(rows(idx).passed)
        tf = true;
        return;
    end
end
end

function [start_sample, end_sample] = resolve_original_analysis_window( ...
        signal, Fs, alarm_type, mode_window)
if ~isstruct(mode_window) || ~isfield(mode_window, 'data_availability_end_sec')
    error('cinc2015_fuzzy_algebra_record_process:InvalidModeWindow', ...
        'mode_window.data_availability_end_sec is required. See ./specs/core/input_spec.md.');
end

end_sample = min(size(signal, 1), ...
    max(1, round(double(mode_window.data_availability_end_sec) * double(Fs))));
if strcmp(alarm_type, 'Ventricular_Tachycardia')
    start_sec = 300 - mode_window.fa_window_sec;
else
    start_sec = 286;
end
start_sample = max(1, round(start_sec * double(Fs)));
start_sample = min(start_sample, end_sample);
end

function result = run_ecg_channel(signal, invalid, alarm_type)
switch alarm_type
    case 'Ventricular_Tachycardia'
        result = getECGresults_105(signal, invalid);
    otherwise
        result = empty_channel_result();
end
end

function result = run_abp_channel(signal, invalid, alarm_type)
switch alarm_type
    case 'Ventricular_Tachycardia'
        result = getABPresults_105(signal, invalid);
    otherwise
        result = empty_channel_result();
end
end

function result = run_pleth_channel(signal, invalid, alarm_type)
switch alarm_type
    case 'Ventricular_Tachycardia'
        result = getABPresults_105(signal, invalid);
    otherwise
        result = empty_channel_result();
end
end

function result = empty_channel_result()
result = struct('qrs', [], 'group', [], 'rr', [], 'lfMaxLength', 0);
end

function alarm_type = original_alarm_name(raw_alarm_type)
normalized = char(cinc2015_normalize_alarm_type(raw_alarm_type));
switch normalized
    case 'ASYSTOLE'
        alarm_type = 'Asystole';
    case 'BRADYCARDIA'
        alarm_type = 'Bradycardia';
    case 'TACHYCARDIA'
        alarm_type = 'Tachycardia';
    case 'VENTRICULAR_TACHYCARDIA'
        alarm_type = 'Ventricular_Tachycardia';
    case 'VENTRICULAR_FLUTTER_FIB'
        alarm_type = 'Ventricular_Flutter_Fib';
    otherwise
        error('cinc2015_fuzzy_algebra_record_process:UnsupportedAlarmType', ...
            'Unsupported Challenge 2015 alarm_type: %s.', normalized);
end
end

function original = empty_original_summary(signal, description, alarm_type)
num_channels = size(signal, 2);
alarm_type = original_alarm_name(alarm_type);
original = struct( ...
    'alarm_type_original', alarm_type, ...
    'start_sample_250hz', NaN, ...
    'end_sample_250hz', NaN, ...
    'invalids', zeros(size(signal, 1), num_channels), ...
    'chan_results', repmat(empty_channel_result(), 1, num_channels), ...
    'channel_roles', classify_description_roles(description));
if strcmp(alarm_type, 'Ventricular_Tachycardia')
    f0_state = build_f0_vt_decision_state(false, false, false, ...
        'original_fuzzy_algebra_execution_failed', struct([]));
    original.f0_decision_state = f0_state;
    original.vt_detail = struct( ...
        'f0_decision_state', struct(), ...
        'vt_specific_predicted_true_alarm', false, ...
        'regular_activity', struct([]), ...
        'ecg_group2_events', struct([]), ...
        'abp_low_variation_events', struct([]), ...
        'final_result_vector', [], ...
        'final_result_max', NaN);
end
end

function telemetry = build_fuzzy_vt_telemetry(alarm_type, record_context, ...
        decision, features)
if ~strcmp(char(cinc2015_normalize_alarm_type(alarm_type)), 'VENTRICULAR_TACHYCARDIA')
    telemetry = struct('record', struct([]), 'criteria', struct([]));
    return;
end

vt_detail = get_field_or_default(features.original, 'vt_detail', struct());
record_id = char(string(get_field_or_default(record_context, 'record_id', '')));
algorithm_key = 'cinc2015_fuzzy_algebra';
criteria = fuzzy_vt_criteria(vt_detail, record_id, algorithm_key, features.original);
record = struct( ...
    'record_id', record_id, ...
    'algorithm_key', algorithm_key, ...
    'alarm_type', 'VENTRICULAR_TACHYCARDIA', ...
    'cinc2015_mode', char(string(get_field_or_default(decision, 'cinc2015_mode', 'real_time'))), ...
    'final_decision', final_decision_label('VENTRICULAR_TACHYCARDIA', decision.predicted_true_alarm), ...
    'decision_score', decision.decision_score, ...
    'decision_source', decision.decision_source, ...
    'decision_applied_from', get_text_field(decision, ...
        'decision_applied_from', 'F0'), ...
    'decision_rule_triggered', decision.decision_rule_triggered, ...
    'status', decision.status, ...
    'failure_reason', decision.failure_reason, ...
    'analysis_window_sec', get_field_or_default(decision.window_metadata, 'model_window_sec', [290 300]), ...
    'analysis_window_samples_250hz', sec_to_samples(get_field_or_default(decision.window_metadata, 'model_window_sec', [290 300]), 250), ...
    'model_sample_rate_hz', 250, ...
    'resample_note', decision.diagnostics.resample_note, ...
    'modalities_available', {features.modalities_available}, ...
    'modalities_used', {split_text_list(decision.modalities_used)}, ...
    'channel_roles', struct('roles', {{cellstr(features.original.channel_roles)}}), ...
    'selected_channels', fuzzy_selected_channels(features.original), ...
    'channel_availability', struct('n_ecg', features.n_ecg_leads, ...
        'n_abp', features.n_abp_leads, 'n_pleth', features.n_pleth_leads), ...
    'criteria_evaluated', {criterion_ids(criteria)}, ...
    'criteria_triggered', {criterion_ids(criteria([criteria.passed] & ~strcmp({criteria.trigger_role}, 'suppress')))}, ...
    'criteria_suppressed', {suppressed_criteria(criteria)}, ...
    'threshold_values', struct('regular_bpm_low', 35, ...
        'regular_bpm_high', 95, 'regular_rr_std_limit_sec', 0.1, ...
        'regular_time_sum_sec', 7, 'vt_group2_min_beats', 4, ...
        'vt_bpm_threshold', 95, 'abp_low_variation_ratio', 0.7, ...
        'abp_low_variation_max_range', 50), ...
    'feature_values', fuzzy_feature_values(vt_detail), ...
    'signal_quality_flags', fuzzy_signal_quality(features), ...
    'invalid_or_flatline_flags', fuzzy_invalid_flags(features), ...
    'detected_events', fuzzy_detected_events(vt_detail), ...
    'fallbacks_used', {fuzzy_fallbacks(decision)}, ...
    'warnings', telemetry_warnings(decision), ...
    'paper_criteria_reference', 'Plesinger et al. 2015 fuzzy algebra VT criteria', ...
    'implementation_reference', 'ecg_algorithms/cinc2015/fuzzy_algebra/testVentTachycardia_105.m');
telemetry = cinc2015_build_vt_telemetry(record, criteria);
end

function criteria = fuzzy_vt_criteria(vt_detail, record_id, algorithm_key, original)
features = fuzzy_feature_values(vt_detail);
criteria = repmat(empty_criterion(), 3, 1);
criteria(1) = make_criterion('fuzzy_vt_regular_activity_suppresses', ...
    'fuzzy_vt', 'Regular activity guard suppresses VT alarm', ...
    'regular_activity_guard', 1, double(features.vt_regular_activity_guard_passed), ...
    features.vt_regular_activity_guard_passed, 'suppress');
criteria(2) = make_criterion('fuzzy_vt_ecg_group2_hr_gt_95_confirms', ...
    'fuzzy_vt', 'ECG group-2 QRS run exceeds VT heart-rate threshold', ...
    'vt_bpm_threshold', 95, features.ecg_group2_bpm_max, ...
    features.ecg_group2_bpm_max > 95, 'trigger');
criteria(3) = make_criterion('fuzzy_vt_abp_low_variation_confirms', ...
    'fuzzy_vt', 'ABP low-variation window supports VT alarm', ...
    'abp_low_variation_score', 0, features.abp_low_variation_score_max, ...
    features.abp_low_variation_score_max > 0, 'trigger');
criteria = localize_fuzzy_vt_criteria(criteria, vt_detail, original);
criteria = attach_criterion_join_keys(criteria, record_id, algorithm_key);
end

function feature_values = fuzzy_feature_values(vt_detail)
regular = get_struct_array(vt_detail, 'regular_activity');
ecg_events = get_struct_array(vt_detail, 'ecg_group2_events');
abp_events = get_struct_array(vt_detail, 'abp_low_variation_events');
final_vector = get_field_or_default(vt_detail, 'final_result_vector', []);
feature_values = struct( ...
    'regular_activity_guard_fields', regular, ...
    'per_ecg_qrs_group2_sequence_fields', ecg_events, ...
    'per_abp_variation_low_variation_fields', abp_events, ...
    'vt_result_vector_R', final_vector, ...
    'vt_max_R', scalar_field(vt_detail, 'final_result_max'), ...
    'vt_regular_activity_guard_passed', any_logical_field(regular, 'passed'), ...
    'vt_lf_ok', all_lf_ok(regular), ...
    'ecg_group2_bpm_max', max_numeric_field(ecg_events, 'bpm'), ...
    'abp_low_variation_score_max', max_numeric_field(abp_events, 'score'));
end

function value = scalar_field(s, field_name)
value = NaN;
if isstruct(s) && isfield(s, field_name) && isnumeric(s.(field_name)) && ...
        isscalar(s.(field_name))
    value = double(s.(field_name));
end
end

function rows = get_struct_array(s, field_name)
rows = struct([]);
if isstruct(s) && isfield(s, field_name) && isstruct(s.(field_name))
    rows = s.(field_name);
end
end

function criteria = localize_fuzzy_vt_criteria(criteria, vt_detail, original)
start_sec = get_numeric_field(original, 'start_sample_250hz', 290 * 250) / 250;
for idx = 1:numel(criteria)
    event = struct('window_sec', [NaN NaN], 'channel', '');
    switch criteria(idx).criterion_id
        case 'fuzzy_vt_ecg_group2_hr_gt_95_confirms'
            event = best_fuzzy_event(get_struct_array(vt_detail, ...
                'ecg_group2_events'), 'bpm', {'qrs_start', 'qrs_end'}, start_sec);
        case 'fuzzy_vt_abp_low_variation_confirms'
            event = best_fuzzy_event(get_struct_array(vt_detail, ...
                'abp_low_variation_events'), 'score', ...
                {'window_start', 'window_end'}, start_sec);
    end
    if all(isfinite(event.window_sec))
        criteria(idx).window_sec = event.window_sec;
        criteria(idx).plot_highlight_region_sec = event.window_sec;
    end
    if strlength(string(event.channel)) > 0
        criteria(idx).channel = char(string(event.channel));
    end
end
end

function event = best_fuzzy_event(rows, score_field, window_fields, start_sec)
event = struct('window_sec', [NaN NaN], 'channel', '');
best_score = -Inf;
for idx = 1:numel(rows)
    if isfield(rows(idx), 'passed') && ~logical(rows(idx).passed)
        continue;
    end
    score = scalar_field(rows(idx), score_field);
    if ~isfinite(score)
        score = 0;
    end
    first_sample = scalar_field(rows(idx), window_fields{1});
    last_sample = scalar_field(rows(idx), window_fields{2});
    if score >= best_score && isfinite(first_sample) && isfinite(last_sample)
        best_score = score;
        event.window_sec = start_sec + ([first_sample, last_sample] - 1) ./ 250;
        if isfield(rows(idx), 'channel')
            event.channel = char(string(rows(idx).channel));
        end
    end
end
end

function tf = any_logical_field(rows, field_name)
tf = false;
for idx = 1:numel(rows)
    if isfield(rows(idx), field_name) && logical(rows(idx).(field_name))
        tf = true;
        return;
    end
end
end

function tf = all_lf_ok(rows)
tf = true;
for idx = 1:numel(rows)
    if isfield(rows(idx), 'lf_max_length') && isfinite(rows(idx).lf_max_length) && ...
            rows(idx).lf_max_length >= 0
        continue;
    end
    tf = false;
end
end

function value = max_numeric_field(rows, field_name)
values = NaN(1, numel(rows));
for idx = 1:numel(rows)
    if isfield(rows(idx), field_name) && isnumeric(rows(idx).(field_name)) && ...
            isscalar(rows(idx).(field_name))
        values(idx) = double(rows(idx).(field_name));
    end
end
values = values(isfinite(values));
if isempty(values)
    value = NaN;
else
    value = max(values);
end
end

function selected = fuzzy_selected_channels(original)
selected = struct( ...
    'ecg_idx', find(original.channel_roles == "ECG"), ...
    'abp_idx', find(original.channel_roles == "ABP"), ...
    'pleth_idx', find(original.channel_roles == "PLETH"));
end

function flags = fuzzy_signal_quality(features)
lead_features = features.lead_features;
flags = struct( ...
    'lead_quality', [lead_features.quality], ...
    'baseline_flags', {cellstr(string({lead_features.baseline_quality_flag}))});
end

function flags = fuzzy_invalid_flags(features)
lead_features = features.lead_features;
flags = struct( ...
    'invalid_fraction', [lead_features.invalid_fraction], ...
    'unreliable_reason', {cellstr(string({lead_features.unreliable_reason}))});
end

function events = fuzzy_detected_events(vt_detail)
events = struct( ...
    'regular_activity', get_struct_array(vt_detail, 'regular_activity'), ...
    'ecg_group2_events', get_struct_array(vt_detail, 'ecg_group2_events'), ...
    'abp_low_variation_events', get_struct_array(vt_detail, 'abp_low_variation_events'));
end

function fallbacks = fuzzy_fallbacks(decision)
fallbacks = {};
if ~strcmp(decision.status, 'ok')
    fallbacks = {decision.failure_reason};
end
end

function warnings = telemetry_warnings(decision)
parts = strings(0, 1);
if ~strcmp(decision.status, 'ok')
    parts(end + 1, 1) = string(decision.failure_reason);
end
warnings = char(strjoin(parts, '; '));
end

function ids = criterion_ids(criteria)
ids = {};
for idx = 1:numel(criteria)
    ids{end + 1} = criteria(idx).criterion_id; %#ok<AGROW>
end
end

function ids = suppressed_criteria(criteria)
ids = {};
for idx = 1:numel(criteria)
    if strcmp(criteria(idx).trigger_role, 'suppress') && criteria(idx).passed
        ids{end + 1} = criteria(idx).criterion_id; %#ok<AGROW>
    end
end
end

function criterion = make_criterion(id, group, description, threshold_name, ...
        threshold_value, measured_value, passed, role)
criterion = empty_criterion();
criterion.criterion_id = id;
criterion.criterion_group = group;
criterion.alarm_type = 'VENTRICULAR_TACHYCARDIA';
criterion.description = description;
criterion.source = 'ported_fuzzy_algebra_testVentTachycardia_105';
criterion.threshold_name = threshold_name;
criterion.threshold_value = threshold_value;
criterion.measured_value = measured_value;
criterion.passed = logical(passed);
criterion.trigger_role = role;
criterion.window_sec = [290 300];
criterion.channel = 'ECG/ABP';
criterion.plot_highlight_region_sec = [290 300];
end

function criterion = empty_criterion()
criterion = struct( ...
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

function criteria = attach_criterion_join_keys(criteria, record_id, algorithm_key)
for idx = 1:numel(criteria)
    criteria(idx).record_id = record_id;
    criteria(idx).algorithm_key = algorithm_key;
end
end

function samples = sec_to_samples(seconds, Fs)
samples = round(double(seconds) .* double(Fs));
end

function values = split_text_list(text)
raw = split(string(text), ',');
raw = strip(raw);
raw = raw(strlength(raw) > 0);
values = cellstr(raw(:).');
end

function label = final_decision_label(alarm_type, predicted_true)
label = char(string(alarm_type) + "_" + string(ternary(predicted_true, 'TRUE', 'FALSE')));
end

function roles = classify_description_roles(description)
roles = strings(1, numel(description));
for idx = 1:numel(description)
    if isECGChannel(description(idx))
        roles(idx) = "ECG";
    elseif isBPChannel(description(idx))
        roles(idx) = "ABP";
    elseif isPLETHChannel(description(idx))
        roles(idx) = "PLETH";
    elseif isRESPChannel(description(idx))
        roles(idx) = "RESP";
    else
        roles(idx) = "UNKNOWN";
    end
end
end

function features = summarize_original_features(original, description)
num_channels = numel(original.chan_results);
usable_mask = ~(original.channel_roles == "RESP" | original.channel_roles == "UNKNOWN");
lead_features = repmat(empty_lead_feature(), sum(usable_mask), 1);
cursor = 0;
for idx = 1:num_channels
    role = char(original.channel_roles(idx));
    if strcmp(role, 'RESP') || strcmp(role, 'UNKNOWN')
        continue;
    end
    cursor = cursor + 1;
    lead_features(cursor) = summarize_channel_result( ...
        original.chan_results(idx), original.invalids(:, idx), description{idx}, role);
end

features = struct( ...
    'lead_features', lead_features, ...
    'n_ecg_leads', sum(original.channel_roles == "ECG"), ...
    'n_abp_leads', sum(original.channel_roles == "ABP"), ...
    'n_pleth_leads', sum(original.channel_roles == "PLETH"), ...
    'modalities_available', {join_unique_modalities(lead_features)}, ...
    'original', original);
end

function feature = empty_lead_feature()
feature = struct( ...
    'lead_name', '', ...
    'modality', '', ...
    'quality', false, ...
    'n_beats', 0, ...
    'median_hr', NaN, ...
    'mean_hr', NaN, ...
    'max_hr', NaN, ...
    'min_hr', NaN, ...
    'max_rr', NaN, ...
    'rr_std', NaN, ...
    'lf_max_length', NaN, ...
    'invalid_fraction', NaN, ...
    'score', NaN, ...
    'baseline_quality_flag', 'unavailable', ...
    'unreliable_reason', '');
end

function feature = summarize_channel_result(chan_result, invalid, lead_name, modality)
feature = empty_lead_feature();
feature.lead_name = char(string(lead_name));
feature.modality = char(string(modality));
feature.n_beats = numel(chan_result.qrs);
feature.lf_max_length = double(get_field_or_default(chan_result, 'lfMaxLength', NaN));
feature.invalid_fraction = mean(double(invalid(:) ~= 0), 'omitnan');

rr = double(chan_result.rr(:));
rr = rr(isfinite(rr) & rr > 0);
if isempty(rr)
    feature.unreliable_reason = 'insufficient_beats';
    feature.score = max(0, min(1, 1 - feature.invalid_fraction));
    return;
end

hr = 60 ./ rr;
feature.median_hr = median(hr);
feature.mean_hr = mean(hr);
feature.max_hr = max(hr);
feature.min_hr = min(hr);
feature.max_rr = max(rr);
feature.rr_std = std(rr);
feature.quality = numel(rr) >= 2 && feature.invalid_fraction == 0;
feature.baseline_quality_flag = ternary(feature.quality, 'usable', 'guarded_by_invalid_or_sparse_rr');
feature.score = channel_score(feature);
if ~feature.quality
    feature.unreliable_reason = 'invalid_or_sparse_rr';
end
end

function score = channel_score(feature)
hr_score = NaN;
if isfinite(feature.median_hr)
    hr_score = max(0, min(1, abs(feature.median_hr - 70) / 140));
end
lf_score = NaN;
if isfinite(feature.lf_max_length)
    lf_score = max(0, min(1, feature.lf_max_length / 4));
end
invalid_score = max(0, min(1, 1 - feature.invalid_fraction));
score = max([hr_score, lf_score, invalid_score], [], 'omitnan');
if isempty(score) || ~isfinite(score)
    score = 0;
end
end

function decision = build_decision(predicted_true, status, failure_reason, trigger, ...
        features, record_context, alarm_type, resample_note)
lead_features = features.lead_features;
lead_scores = [lead_features.score];
lead_scores = lead_scores(isfinite(lead_scores));
[highest, second_highest, gap, sorted_text] = summarize_scores(lead_scores);
beat_counts = [lead_features.n_beats];
if isempty(beat_counts)
    beat_counts = NaN;
end

decision = struct();
decision.predicted_true_alarm = logical(predicted_true);
decision.decision_score = ternary(predicted_true, 0.85, 0.15);
decision.decision_source = 'ported_plesinger_klimes_halamek_jurak_2015_fuzzy_algebra_original_rules';
decision.decision_applied_from = 'F0';
decision.status = status;
decision.failure_reason = failure_reason;
decision.decision_rule_triggered = trigger;
decision.n_ecg_leads = features.n_ecg_leads;
decision.n_alarm_beats = max(beat_counts, [], 'omitnan');
decision.uncertainty_flag = ~strcmp(status, 'ok') || isempty(lead_scores);
decision.readiness_or_baseline_quality_flag = ternary(strcmp(status, 'ok'), ...
    'original_fuzzy_rules_ready', 'original_fuzzy_rules_guarded');
decision.highest_lead_score = highest;
decision.second_highest_lead_score = second_highest;
decision.lead_score_gap_top1_top2 = gap;
decision.n_leads_above_threshold = sum(lead_scores >= 0.5);
decision.dominant_lead = dominant_lead(lead_features);
decision.record_baseline_quality_flag = ternary(any([lead_features.quality]), ...
    'available', 'unreliable');
decision.readiness_flag = strcmp(status, 'ok');
decision.n_sustained = sum(beat_counts >= 5);
decision.n_transient = sum(beat_counts > 0 & beat_counts < 5);
decision.n_low = sum(isfinite([lead_features.median_hr]) & [lead_features.median_hr] < 55);
decision.n_unreliable = sum(~[lead_features.quality]);
decision.lead_scores_sorted = sorted_text;
decision.lead_summary = summarize_leads(lead_features);
decision.threshold_provenance = threshold_provenance();
decision.frozen_params = frozen_params();
decision.migration_fidelity = 'ported_original_matlab_rules';
decision.modalities_used = char(strjoin(features.modalities_available, ','));
decision.diagnostics = struct( ...
    'alarm_type', char(cinc2015_normalize_alarm_type(alarm_type)), ...
    'original_alarm_type', features.original.alarm_type_original, ...
    'true_label', get_field_or_default(record_context, 'true_label', ''), ...
    'feature_count', numel(lead_features), ...
    'model_sample_rate_hz', 250, ...
    'resample_note', resample_note, ...
    'original_start_sample_250hz', features.original.start_sample_250hz, ...
    'original_end_sample_250hz', features.original.end_sample_250hz);
decision.window_metadata = struct( ...
    'alarm_onset_sec', get_numeric_field(record_context, 'alarm_onset_sec', 300), ...
    'model_window_sec', [features.original.start_sample_250hz features.original.end_sample_250hz] ./ 250, ...
    'schema_reference', './specs/core/input_spec.md');
end

function provenance = threshold_provenance()
provenance = struct( ...
    'threshold_source', 'ported_plesinger_klimes_halamek_jurak_2015_original_rules', ...
    'split_used_for_tuning', 'public_training_hand_tuned_rules', ...
    'paper_title', ['False Alarms in Intensive Care Unit Monitors Detection of ' ...
        'Life-threatening Arrhythmias Using Elementary Algebra, Descriptive Statistics and Fuzzy Logic'], ...
    'schema_reference', './specs/core/input_spec.md');
end

function params = frozen_params()
params = struct( ...
    'model_sample_rate_hz', 250, ...
    'analysis_window_sec_default', [286 300], ...
    'analysis_window_sec_vt', [290 300], ...
    'regular_hr_bpm_low', 45, ...
    'regular_hr_bpm_high', 135, ...
    'regular_rr_std_limit_sec', 0.025, ...
    'asystole_gap_sec', 3.2, ...
    'bradycardia_bpm_threshold', 46, ...
    'tachycardia_bpm_threshold', 130, ...
    'vt_group2_min_beats', 4, ...
    'vt_bpm_threshold', 95, ...
    'vf_lfmax_sec_threshold', 3, ...
    'vf_abp_std_threshold', 6, ...
    'invalid_ecg_limits', [-7 7 0.005 8 0.02], ...
    'invalid_abp_limits', [0 300 0.0001 250 0], ...
    'invalid_pleth_limits', [-6 6 0.005 7 0], ...
    'schema_reference', './specs/core/input_spec.md');
end

function detail = build_fuzzy_algebra_detail(original)
vt_detail = compact_vt_detail(get_field_or_default(original, ...
    'vt_detail', struct()));
detail = struct( ...
    'schema_version', 'cinc2015_fuzzy_algebra_internal_detail.v1', ...
    'alarm_type_original', get_text_field(original, ...
        'alarm_type_original', ''), ...
    'cinc2015_mode', get_text_field(original, 'cinc2015_mode', ''), ...
    'analysis_window_samples_250hz', [ ...
        get_numeric_field(original, 'start_sample_250hz', NaN), ...
        get_numeric_field(original, 'end_sample_250hz', NaN)], ...
    'f0_decision_state', get_field_or_default(original, ...
        'f0_decision_state', struct()), ...
    'vt_detail', vt_detail, ...
    'regular_activity_rows', vt_detail.regular_activity, ...
    'schema_reference', './specs/core/input_spec.md');
end

function detail = compact_vt_detail(vt_detail)
f0_state = get_field_or_default(vt_detail, 'f0_decision_state', struct());
final_vector = get_field_or_default(vt_detail, 'final_result_vector', []);
detail = struct( ...
    'schema_version', 'cinc2015_fuzzy_algebra_vt_detail.v1', ...
    'f0_decision_state', f0_state, ...
    'vt_specific_predicted_true_alarm', get_logical_field(vt_detail, ...
        'vt_specific_predicted_true_alarm', false), ...
    'regular_activity', get_struct_array(vt_detail, 'regular_activity'), ...
    'ecg_group2_events', get_struct_array(vt_detail, ...
        'ecg_group2_events'), ...
    'abp_low_variation_events', get_struct_array(vt_detail, ...
        'abp_low_variation_events'), ...
    'final_result_max', scalar_field(vt_detail, 'final_result_max'), ...
    'final_result_vector_length', numel(final_vector), ...
    'schema_reference', './specs/core/input_spec.md');
end

function rows = build_lead_diagnostics(features, record_context, decision)
lead_features = features.lead_features;
if isempty(lead_features)
    rows = struct([]);
    return;
end
rows = repmat(cinc2015_empty_lead_row(), numel(lead_features), 1);
for idx = 1:numel(lead_features)
    feature = lead_features(idx);
    rows(idx).record_id = char(string(get_field_or_default(record_context, 'record_id', '')));
    rows(idx).method_name = 'cinc2015_fuzzy_algebra';
    rows(idx).split = char(string(get_field_or_default(record_context, 'split', 'training')));
    rows(idx).lead_name = feature.lead_name;
    rows(idx).lead_score = feature.score;
    rows(idx).lead_high_fraction = double(feature.quality);
    rows(idx).lead_topk_mean = feature.score;
    rows(idx).n_high_anomaly_beats = feature.n_beats;
    rows(idx).longest_high_anomaly_run = feature.n_beats;
    rows(idx).pre_alarm_n_beats = feature.n_beats;
    rows(idx).pre_alarm_median = feature.median_hr;
    rows(idx).pre_alarm_iqr = feature.max_hr - feature.min_hr;
    rows(idx).pre_alarm_scale = feature.max_rr;
    rows(idx).alarm_median = decision.decision_score;
    rows(idx).delta_score = feature.lf_max_length;
    rows(idx).onset_score = decision.decision_score;
    rows(idx).sustain_score = feature.mean_hr;
    rows(idx).max_z_score = feature.max_hr;
    rows(idx).lead_state = feature.modality;
    rows(idx).max_anomaly = feature.score;
    rows(idx).anomaly_variability = feature.rr_std;
    rows(idx).fragmentation_score = feature.invalid_fraction;
    rows(idx).unreliable_reason = feature.unreliable_reason;
    rows(idx).baseline_quality_flag = feature.baseline_quality_flag;
end
end

function [highest, second_highest, gap, sorted_text] = summarize_scores(scores)
if isempty(scores)
    highest = NaN;
    second_highest = NaN;
    gap = NaN;
    sorted_text = '';
    return;
end
scores = sort(scores(:), 'descend');
highest = scores(1);
if numel(scores) >= 2
    second_highest = scores(2);
    gap = highest - second_highest;
else
    second_highest = NaN;
    gap = NaN;
end
sorted_text = char(strjoin(compose('%.4f', scores), ','));
end

function lead_name = dominant_lead(features)
lead_name = '';
if isempty(features)
    return;
end
scores = [features.score];
scores(~isfinite(scores)) = -Inf;
[best_score, idx] = max(scores);
if isfinite(best_score)
    lead_name = features(idx).lead_name;
end
end

function text = summarize_leads(features)
parts = strings(numel(features), 1);
for idx = 1:numel(features)
    parts(idx) = sprintf('%s:%s:n=%d:hr=%.1f:lf=%.3f:invalid=%.3f', ...
        features(idx).lead_name, features(idx).modality, features(idx).n_beats, ...
        features(idx).median_hr, features(idx).lf_max_length, features(idx).invalid_fraction);
end
text = char(strjoin(parts, ';'));
end

function modalities = join_unique_modalities(features)
modalities = strings(0, 1);
for idx = 1:numel(features)
    modality = string(features(idx).modality);
    if strlength(modality) > 0 && ~any(modalities == modality)
        modalities(end + 1, 1) = modality; %#ok<AGROW>
    end
end
modalities = cellstr(modalities(:).');
end

function alarm_sample_local = resolve_alarm_sample(n_samples, Fs, alarm_onset_sec, window_start_sample)
alarm_sample_full = max(1, floor(alarm_onset_sec * Fs));
alarm_sample_local = alarm_sample_full - max(0, round(window_start_sample) - 1);
alarm_sample_local = max(1, min(n_samples, alarm_sample_local));
end

function [beat_start, beat_end] = compatibility_alarm_interval(n_samples, Fs, alarm_sample)
half_width = max(1, round(0.5 * Fs));
beat_start = max(1, alarm_sample - half_width);
beat_end = min(n_samples, alarm_sample + half_width);
if beat_start > beat_end
    beat_start = alarm_sample;
    beat_end = alarm_sample;
end
end

function value = get_numeric_field(s, field_name, default_value)
value = default_value;
if isstruct(s) && isfield(s, field_name) && ~isempty(s.(field_name)) && ...
        isnumeric(s.(field_name)) && isscalar(s.(field_name))
    value = double(s.(field_name));
end
end

function value = get_field_or_default(s, field_name, default_value)
value = default_value;
if isstruct(s) && isfield(s, field_name)
    value = s.(field_name);
end
end

function value = get_logical_field(s, field_name, default_value)
value = default_value;
if isstruct(s) && isfield(s, field_name) && ~isempty(s.(field_name)) && ...
        ((islogical(s.(field_name)) && isscalar(s.(field_name))) || ...
        (isnumeric(s.(field_name)) && isscalar(s.(field_name))))
    value = logical(s.(field_name));
end
end

function text = get_text_field(s, field_name, default_value)
text = char(string(default_value));
if isstruct(s) && isfield(s, field_name) && ~isempty(s.(field_name))
    text = char(string(s.(field_name)));
end
end

function out = ternary(cond, a, b)
if cond
    out = a;
else
    out = b;
end
end
