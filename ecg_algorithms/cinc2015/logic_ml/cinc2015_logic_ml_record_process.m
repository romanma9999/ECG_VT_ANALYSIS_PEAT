function record_output = cinc2015_logic_ml_record_process(record_input)
% CINC2015_LOGIC_ML_RECORD_PROCESS Ported Challenge 2015 logic/ML decision.
% Reference: ./specs/core/input_spec.md
% MATLAB R2024b baseline.
%
% Pipeline-native adapter for the Kalidas/Tamil Challenge 2015 entry. The
% original GPL MATLAB predictive helpers and trained SVM model files are
% vendored in this folder; this boundary validates the canonical
% record_input contract, maps repository channel metadata to the original
% ECG/PPG call shape, and emits canonical record-decision diagnostics.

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
signal_names = signal_descriptions(record_input.siginfo, size(signal, 2));
channel_roles = classify_channels(signal_names);

[model_signal, model_Fs, resample_note] = resample_for_original_model(signal, Fs);
selection = select_original_channels( ...
    model_signal, signal_names, channel_roles, alarm_type);
[predicted_true, status, failure_reason, trigger, vt_detail] = run_original_logic_ml( ...
    alarm_type, selection, model_Fs);
features = summarize_selected_channels(model_signal, model_Fs, signal_names, selection);
decision = build_decision(predicted_true, status, failure_reason, trigger, ...
    features, record_context, alarm_type, resample_note);
decision = cinc2015_attach_mode_metadata(decision, mode_info, mode_window);
lead_rows = build_lead_diagnostics(features, record_context, decision);
vt_telemetry = build_logic_ml_vt_telemetry(alarm_type, record_context, ...
    decision, features, selection, mode_window, vt_detail);

alarm_sample_local = resolve_alarm_sample(size(signal, 1), Fs, alarm_onset_sec, ...
    window_start_sample);
[beat_start, beat_end] = compatibility_alarm_interval(size(signal, 1), Fs, ...
    alarm_sample_local);

record_output = struct( ...
    'beat_start', beat_start, ...
    'beat_end', beat_end, ...
    'per_policy_results', struct( ...
        'policy_name', "cinc2015_logic_ml_record_decision", ...
        'per_beat_anomaly', decision.decision_score), ...
    'cinc2015_record_decision', decision, ...
    'cinc2015_lead_diagnostics', lead_rows, ...
    'cinc2015_vt_telemetry', vt_telemetry);
end

function validate_record_input(record_input)
if ~isstruct(record_input) || ~isscalar(record_input)
    error('cinc2015_logic_ml_record_process:InvalidInput', ...
        'record_input must be a scalar struct. See ./specs/core/input_spec.md.');
end
required = {'signal', 'Fs', 'siginfo', 'record_decision_context'};
missing = required(~isfield(record_input, required));
if ~isempty(missing)
    error('cinc2015_logic_ml_record_process:MissingField', ...
        'record_input is missing fields: %s. See ./specs/core/input_spec.md.', strjoin(missing, ', '));
end
if ~(isnumeric(record_input.signal) && ismatrix(record_input.signal) && ...
        ~isempty(record_input.signal))
    error('cinc2015_logic_ml_record_process:InvalidSignal', ...
        'record_input.signal must be a non-empty numeric matrix.');
end
if ~(isnumeric(record_input.Fs) && isscalar(record_input.Fs) && ...
        isfinite(record_input.Fs) && record_input.Fs > 0)
    error('cinc2015_logic_ml_record_process:InvalidFs', ...
        'record_input.Fs must be a positive scalar.');
end
if ~isstruct(record_input.record_decision_context) || ...
        ~isfield(record_input.record_decision_context, 'alarm_type')
    error('cinc2015_logic_ml_record_process:InvalidDecisionContext', ...
        'record_decision_context.alarm_type is required before CINC2015 processing.');
end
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

function roles = classify_channels(names)
upper_names = upper(string(names));
is_pleth = contains(upper_names, "PLETH") | contains(upper_names, "PPG");
is_abp = (contains(upper_names, "ABP") | contains(upper_names, "ART") | ...
    contains(upper_names, "BP")) & ~is_pleth;
is_resp = contains(upper_names, "RESP");
is_ecg = ~(is_pleth | is_abp | is_resp);
roles = struct( ...
    'ecg', find(is_ecg), ...
    'pleth', find(is_pleth), ...
    'abp', find(is_abp), ...
    'resp', find(is_resp));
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
    error('cinc2015_logic_ml_record_process:ResampleFailed', ...
        'Failed to resample CINC2015 logic/ML input to 250 Hz: %s', ME.message);
end
model_signal = align_resampled_model_length(model_signal, size(signal, 1), Fs, target_Fs);
resample_note = sprintf('resampled_%g_to_%d_hz', Fs, target_Fs);
end

function model_signal = align_resampled_model_length(model_signal, input_samples, Fs, target_Fs)
target_samples = max(1, round(double(input_samples) * target_Fs / Fs));
current_samples = size(model_signal, 1);
if current_samples > target_samples
    model_signal = model_signal(1:target_samples, :);
elseif current_samples < target_samples
    model_signal = [model_signal; repmat(model_signal(end, :), ...
        target_samples - current_samples, 1)];
end
end

function selection = select_original_channels(signal, names, roles, alarm_type)
ecg_idx = roles.ecg(:).';
if numel(ecg_idx) < 2 && size(signal, 2) >= 2
    ecg_idx = 1:2;
end
pleth_idx = roles.pleth(:).';
abp_idx = roles.abp(:).';
if ~isempty(pleth_idx)
    pulsatile_idx = pleth_idx(1);
    pulsatile_role = 'PLETH';
elseif ~isempty(abp_idx)
    pulsatile_idx = abp_idx(1);
    pulsatile_role = 'ABP';
else
    pulsatile_idx = [];
    pulsatile_role = '';
end
normalized_alarm_type = char(cinc2015_normalize_alarm_type(alarm_type));
requires_pulsatile = any(strcmp(normalized_alarm_type, ...
    {'ASYSTOLE', 'BRADYCARDIA', 'TACHYCARDIA'}));

selection = struct( ...
    'ready', numel(ecg_idx) >= 2 && ...
        (~requires_pulsatile || ~isempty(pulsatile_idx)), ...
    'ecg_idx', ecg_idx(1:min(2, numel(ecg_idx))), ...
    'pulsatile_idx', pulsatile_idx, ...
    'pulsatile_role', pulsatile_role, ...
    'ecg1', [], ...
    'ecg2', [], ...
    'ppg', [], ...
    'modalities', {{}}, ...
    'ecg_names', {{}}, ...
    'pulsatile_name', '', ...
    'failure_reason', '');

if numel(ecg_idx) < 2
    selection.failure_reason = 'requires_two_ecg_channels';
    return;
end
selection.ecg1 = signal(:, ecg_idx(1)).';
selection.ecg2 = signal(:, ecg_idx(2)).';
selection.modalities = {'ECG'};
selection.ecg_names = cellstr(names(selection.ecg_idx));

if requires_pulsatile && isempty(pulsatile_idx)
    selection.failure_reason = 'requires_pleth_or_abp_channel';
    return;
end

if ~isempty(pulsatile_idx)
    selection.ppg = signal(:, pulsatile_idx).';
    selection.modalities = {'ECG', pulsatile_role};
    selection.pulsatile_name = char(names(pulsatile_idx));
end
end

function [predicted_true, status, failure_reason, trigger, vt_detail] = run_original_logic_ml( ...
        alarm_type, selection, Fs)
predicted_true = false;
status = 'ok';
failure_reason = '';
trigger = ''; %#ok<NASGU>
vt_detail = struct();

if ~selection.ready
    trigger = 'original_missing_modality_default_false';
    failure_reason = selection.failure_reason;
    return;
end

alarm_type = char(cinc2015_normalize_alarm_type(alarm_type));
try
    switch alarm_type
        case 'VENTRICULAR_TACHYCARDIA'
            [predicted_true, vt_detail] = predictVtch(selection.ecg1, ...
                selection.ecg2, Fs);
            predicted_true = logical(predicted_true);
            trigger = 'predictVtch_original_svm_autocorr_guard';
        otherwise
            error('cinc2015_logic_ml_record_process:UnsupportedAlarmType', ...
                'Unsupported Challenge 2015 alarm_type: %s.', alarm_type);
    end
catch ME
    status = 'failed';
    failure_reason = sprintf('%s: %s', ME.identifier, ME.message);
    trigger = 'original_logic_ml_execution_failed';
    predicted_true = false;
    vt_detail = struct();
end
end

function telemetry = build_logic_ml_vt_telemetry(alarm_type, record_context, ...
        decision, features, selection, ~, vt_detail)
if ~strcmp(char(cinc2015_normalize_alarm_type(alarm_type)), 'VENTRICULAR_TACHYCARDIA')
    telemetry = struct('record', struct([]), 'criteria', struct([]));
    return;
end

record_id = char(string(get_field_or_default(record_context, 'record_id', '')));
algorithm_key = 'cinc2015_logic_ml';
criteria = logic_ml_vt_criteria(vt_detail, record_id, algorithm_key, selection);
record = struct( ...
    'record_id', record_id, ...
    'algorithm_key', algorithm_key, ...
    'alarm_type', 'VENTRICULAR_TACHYCARDIA', ...
    'cinc2015_mode', char(string(get_field_or_default(decision, 'cinc2015_mode', 'real_time'))), ...
    'final_decision', final_decision_label('VENTRICULAR_TACHYCARDIA', decision.predicted_true_alarm), ...
    'decision_score', decision.decision_score, ...
    'decision_source', decision.decision_source, ...
    'decision_rule_triggered', decision.decision_rule_triggered, ...
    'status', decision.status, ...
    'failure_reason', decision.failure_reason, ...
    'analysis_window_sec', get_field_or_default(decision.window_metadata, 'model_window_sec', [290 300]), ...
    'analysis_window_samples_250hz', sec_to_samples(get_field_or_default(decision.window_metadata, 'model_window_sec', [290 300]), 250), ...
    'model_sample_rate_hz', 250, ...
    'resample_note', decision.diagnostics.resample_note, ...
    'modalities_available', {features.modalities_available}, ...
    'modalities_used', {split_text_list(decision.modalities_used)}, ...
    'channel_roles', struct('ECG', selection.ecg_idx, 'pulsatile', selection.pulsatile_idx), ...
    'selected_channels', struct('ecg_idx', selection.ecg_idx, 'pulsatile_idx', selection.pulsatile_idx), ...
    'channel_availability', struct('ready', selection.ready, ...
        'failure_reason', selection.failure_reason), ...
    'criteria_evaluated', {criterion_ids(criteria)}, ...
    'criteria_triggered', {criterion_ids(criteria([criteria.passed]))}, ...
    'criteria_suppressed', {suppressed_criteria(criteria)}, ...
    'threshold_values', struct('vt_high_confidence_score', -1.1, ...
        'vt_score_run_score', -0.2, 'vt_score_run_high_confidence', -1.0, ...
        'autocorr_second_peak', 0.4, 'qr_qs_run_bpm', 97, ...
        'high_confidence_ratio', 0.74), ...
    'feature_values', logic_ml_feature_values(vt_detail), ...
    'signal_quality_flags', struct('ready', selection.ready), ...
    'invalid_or_flatline_flags', logic_ml_flat_flags(vt_detail), ...
    'detected_events', logic_ml_detected_events(vt_detail), ...
    'fallbacks_used', {logic_ml_fallbacks(selection, decision)}, ...
    'warnings', telemetry_warnings(decision), ...
    'paper_criteria_reference', 'Kalidas and Tamil 2015 Challenge VT SVM/autocorrelation criteria', ...
    'implementation_reference', 'ecg_algorithms/cinc2015/logic_ml/predictVtch.m');
telemetry = cinc2015_build_vt_telemetry(record, criteria);
end

function criteria = logic_ml_vt_criteria(vt_detail, record_id, algorithm_key, selection)
features = logic_ml_feature_values(vt_detail);
criteria = repmat(empty_criterion(), 4, 1);
criteria(1) = make_criterion('logic_ml_vt_svm_high_confidence_positive', ...
    'logic_ml_vt', 'SVM positive windows exceed high-confidence ratio', ...
    'vt_high_confidence_score', -1.1, features.high_confidence_ratio, ...
    features.high_confidence_ratio > 0.74, 'trigger');
criteria(2) = make_criterion('logic_ml_vt_autocorr_periodic_complexes', ...
    'logic_ml_vt', 'Autocorrelation supports periodic ventricular complexes', ...
    'autocorr_second_peak', 0.4, features.autocorr_second_peak_max, ...
    features.autocorr_second_peak_max > 0.4, 'trigger');
criteria(3) = make_criterion('logic_ml_vt_qr_qs_run_hr_confirms', ...
    'logic_ml_vt', 'QR/QS morphology run implies VT heart rate', ...
    'qr_qs_run_bpm', 97, features.qr_qs_run_bpm_max, ...
    features.qr_qs_run_bpm_max >= 97, 'trigger');
criteria(4) = make_criterion('logic_ml_vt_noise_like_spectral_positive_suppressed', ...
    'logic_ml_vt', 'Noise-like SVM positives suppressed by weak autocorrelation', ...
    'autocorr_peak_count', 3, features.autocorr_peak_count_max, ...
    features.autocorr_peak_count_max <= 2 && features.positive_window_count > 0, ...
    'suppress');
criteria = localize_logic_ml_vt_criteria(criteria, vt_detail, selection);
criteria = attach_criterion_join_keys(criteria, record_id, algorithm_key);
end

function feature_values = logic_ml_feature_values(vt_detail)
leads = get_vt_leads(vt_detail);
high_confidence_ratio = max_numeric([leads.high_confidence_ratio]);
autocorr_second = max_numeric([leads.autocorr_second_peak]);
autocorr_peak_count = 0;
positive_count = 0;
high_conf_count = 0;
score_run_max = 0;
qr_qs_bpm = NaN;
for idx = 1:numel(leads)
    autocorr_peak_count = max(autocorr_peak_count, numel(leads(idx).autocorr_peak_values));
    positive_count = positive_count + numel(leads(idx).positive_window_indices);
    high_conf_count = high_conf_count + numel(leads(idx).high_confidence_positive_indices);
    score_run_max = max(score_run_max, leads(idx).score_run_count_max);
    qr_qs_bpm = max_numeric([qr_qs_bpm, leads(idx).qr_qs_run_bpm_values]);
end
feature_values = struct( ...
    'svm_2s_window_psd_labels_scores', {logic_ml_svm_windows(leads)}, ...
    'positive_high_confidence_windows', high_conf_count, ...
    'score_run_counts', score_run_max, ...
    'high_confidence_ratio', high_confidence_ratio, ...
    'r_peaks_amplitudes_classes_run_lengths', {logic_ml_r_peak_runs(leads)}, ...
    'autocorr_peak_values', {logic_ml_autocorr_peaks(leads)}, ...
    'autocorr_second_peak_max', autocorr_second, ...
    'autocorr_peak_count_max', autocorr_peak_count, ...
    'qr_qs_run_length_bpm', qr_qs_bpm, ...
    'qr_qs_run_bpm_max', qr_qs_bpm, ...
    'positive_window_count', positive_count);
end

function leads = get_vt_leads(vt_detail)
if isstruct(vt_detail) && isfield(vt_detail, 'leads') && ~isempty(vt_detail.leads)
    leads = vt_detail.leads;
else
    leads = repmat(empty_vt_lead(), 1, 0);
end
end

function lead = empty_vt_lead()
lead = struct( ...
    'lead_index', 0, ...
    'num_segments', 0, ...
    'high_confidence_ratio', NaN, ...
    'autocorr_second_peak', NaN, ...
    'autocorr_peak_values', [], ...
    'positive_window_indices', [], ...
    'high_confidence_positive_indices', [], ...
    'score_run_count_max', 0, ...
    'score_run_start_index', NaN, ...
    'score_run_end_index', NaN, ...
    'autocorr_window_samples', [NaN NaN], ...
    'r_peak_indices', [], ...
    'r_peak_class_run_starts', [], ...
    'qr_qs_run_bpm_values', [], ...
    'r_peak_class_run_lengths', [], ...
    'r_peak_classes', [], ...
    'svm_labels', [], ...
    'svm_score_column1', [], ...
    'flat_flag', false);
end

function criteria = localize_logic_ml_vt_criteria(criteria, vt_detail, selection)
leads = get_vt_leads(vt_detail);
lead_names = selected_ecg_channel_names(selection);
for idx = 1:numel(criteria)
    event = struct('window_sec', [NaN NaN], 'channel', '');
    switch criteria(idx).criterion_id
        case 'logic_ml_vt_svm_high_confidence_positive'
            event = best_svm_window_event(leads, lead_names, ...
                'high_confidence_positive_indices');
        case 'logic_ml_vt_autocorr_periodic_complexes'
            event = best_autocorr_event(leads, lead_names);
        case 'logic_ml_vt_qr_qs_run_hr_confirms'
            event = best_qr_qs_run_event(leads, lead_names);
        case 'logic_ml_vt_noise_like_spectral_positive_suppressed'
            event = best_svm_window_event(leads, lead_names, ...
                'positive_window_indices');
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

function names = selected_ecg_channel_names(selection)
names = strings(1, 0);
if isstruct(selection) && isfield(selection, 'ecg_names') && ~isempty(selection.ecg_names)
    names = string(selection.ecg_names);
end
end

function event = best_svm_window_event(leads, lead_names, field_name)
event = empty_localized_event();
best_count = -Inf;
for idx = 1:numel(leads)
    indices = [];
    if isfield(leads(idx), field_name)
        indices = double(leads(idx).(field_name));
    end
    indices = indices(isfinite(indices) & indices >= 1);
    if isempty(indices)
        continue;
    end
    if numel(indices) > best_count
        best_count = numel(indices);
        event.window_sec = svm_window_index_to_sec(indices(1));
        event.channel = lead_name_for_event(leads(idx).lead_index, lead_names);
    end
end
end

function event = best_autocorr_event(leads, lead_names)
event = empty_localized_event();
best_value = -Inf;
for idx = 1:numel(leads)
    value = scalar_or_nan(get_field_or_default(leads(idx), ...
        'autocorr_second_peak', NaN));
    window_samples = get_field_or_default(leads(idx), ...
        'autocorr_window_samples', [NaN NaN]);
    if isfinite(value) && value > best_value && numel(window_samples) >= 2 && ...
            all(isfinite(double(window_samples(1:2))))
        best_value = value;
        event.window_sec = logic_ml_sample_window_to_sec(window_samples(1:2));
        event.channel = lead_name_for_event(leads(idx).lead_index, lead_names);
    end
end
end

function event = best_qr_qs_run_event(leads, lead_names)
event = empty_localized_event();
best_bpm = -Inf;
for lead_idx = 1:numel(leads)
    lead = leads(lead_idx);
    r_peak_indices = double(get_field_or_default(lead, 'r_peak_indices', []));
    run_lengths = double(get_field_or_default(lead, 'r_peak_class_run_lengths', []));
    run_starts = double(get_field_or_default(lead, 'r_peak_class_run_starts', []));
    if isempty(r_peak_indices) || isempty(run_lengths) || isempty(run_starts)
        continue;
    end
    for run_idx = 1:min(numel(run_lengths), numel(run_starts))
        run_len = run_lengths(run_idx);
        if ~isfinite(run_len) || abs(run_len) < 4 || ...
                (run_len <= -4 && abs(run_len) == numel(r_peak_indices))
            continue;
        end
        run_start = abs(run_starts(run_idx));
        for offset = 1:(abs(run_len) - 3)
            start_idx = run_start + offset - 1;
            end_idx = start_idx + 3;
            if start_idx < 1 || end_idx > numel(r_peak_indices)
                continue;
            end
            rblock = (r_peak_indices(end_idx) - r_peak_indices(start_idx)) / 3;
            if rblock <= 0
                continue;
            end
            bpm = (250 / rblock) * 60;
            if bpm > best_bpm
                best_bpm = bpm;
                event.window_sec = logic_ml_sample_window_to_sec( ...
                    [r_peak_indices(start_idx), r_peak_indices(end_idx)]);
                event.channel = lead_name_for_event(lead.lead_index, lead_names);
            end
        end
    end
end
end

function event = empty_localized_event()
event = struct('window_sec', [NaN NaN], 'channel', '');
end

function window_sec = svm_window_index_to_sec(window_index)
start_sec = 288 + (double(window_index) - 1) * 0.2;
window_sec = [start_sec, start_sec + 2];
end

function window_sec = logic_ml_sample_window_to_sec(sample_window)
sample_window = double(sample_window(:)).';
window_sec = 288 + (sample_window(1:2) - 1) ./ 250;
end

function channel = lead_name_for_event(lead_index, lead_names)
channel = "ECG";
if isfinite(double(lead_index)) && lead_index >= 1 && lead_index <= numel(lead_names) && ...
        strlength(strtrim(lead_names(lead_index))) > 0
    channel = strtrim(lead_names(lead_index));
end
end

function value = scalar_or_nan(value)
if ~(isnumeric(value) && isscalar(value) && isfinite(value))
    value = NaN;
else
    value = double(value);
end
end

function value = max_numeric(values)
values = double(values);
values = values(isfinite(values));
if isempty(values)
    value = NaN;
else
    value = max(values);
end
end

function items = logic_ml_svm_windows(leads)
items = cell(1, numel(leads));
for idx = 1:numel(leads)
    items{idx} = struct('lead_index', leads(idx).lead_index, ...
        'labels', leads(idx).svm_labels, ...
        'score_column1', leads(idx).svm_score_column1, ...
        'positive_window_indices', leads(idx).positive_window_indices, ...
        'high_confidence_positive_indices', leads(idx).high_confidence_positive_indices);
end
end

function items = logic_ml_r_peak_runs(leads)
items = cell(1, numel(leads));
for idx = 1:numel(leads)
    items{idx} = struct('lead_index', leads(idx).lead_index, ...
        'classes', leads(idx).r_peak_classes, ...
        'run_lengths', leads(idx).r_peak_class_run_lengths);
end
end

function items = logic_ml_autocorr_peaks(leads)
items = cell(1, numel(leads));
for idx = 1:numel(leads)
    items{idx} = struct('lead_index', leads(idx).lead_index, ...
        'peak_values', leads(idx).autocorr_peak_values);
end
end

function flags = logic_ml_flat_flags(vt_detail)
leads = get_vt_leads(vt_detail);
flags = struct('flat_lead_flags', [leads.flat_flag]);
end

function events = logic_ml_detected_events(vt_detail)
leads = get_vt_leads(vt_detail);
events = struct('lead_events', {logic_ml_svm_windows(leads)});
end

function fallbacks = logic_ml_fallbacks(selection, decision)
fallbacks = {};
if ~selection.ready
    fallbacks = {selection.failure_reason};
elseif ~strcmp(decision.status, 'ok')
    fallbacks = {decision.failure_reason};
end
end

function warnings = telemetry_warnings(decision)
warnings = '';
if ~strcmp(decision.status, 'ok')
    warnings = decision.failure_reason;
end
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
criterion.source = 'ported_logic_ml_predictVtch';
criterion.threshold_name = threshold_name;
criterion.threshold_value = threshold_value;
criterion.measured_value = measured_value;
criterion.passed = logical(passed);
criterion.trigger_role = role;
criterion.window_sec = [290 300];
criterion.channel = 'ECG';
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

function features = summarize_selected_channels(signal, Fs, names, selection)
lead_features = repmat(empty_lead_feature(), ...
    numel(selection.ecg_idx) + double(~isempty(selection.pulsatile_idx)), 1);
cursor = 0;
for idx = 1:numel(selection.ecg_idx)
    channel_idx = selection.ecg_idx(idx);
    cursor = cursor + 1;
    lead_features(cursor) = summarize_channel(signal(:, channel_idx), Fs, ...
        names(channel_idx), 'ECG');
end
if ~isempty(selection.pulsatile_idx)
    cursor = cursor + 1;
    lead_features(cursor) = summarize_channel(signal(:, selection.pulsatile_idx), Fs, ...
        names(selection.pulsatile_idx), selection.pulsatile_role);
end

features = struct( ...
    'lead_features', lead_features, ...
    'n_ecg_leads', numel(selection.ecg_idx), ...
    'modalities_available', {join_unique_modalities(lead_features)});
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
    'score', NaN, ...
    'baseline_quality_flag', 'unavailable', ...
    'unreliable_reason', '');
end

function feature = summarize_channel(raw_signal, Fs, lead_name, modality)
feature = empty_lead_feature();
feature.lead_name = char(string(lead_name));
feature.modality = char(string(modality));

segment = last_seconds(raw_signal, Fs, 10);
segment = sanitize_signal(segment);
if numel(segment) < max(8, round(2 * Fs)) || std(segment) <= eps
    feature.unreliable_reason = 'flat_or_short_signal';
    feature.score = 0;
    return;
end

peaks = detect_peak_train(segment, Fs, strcmp(feature.modality, 'ECG'));
stats = summarize_peak_train(peaks, Fs);
feature.n_beats = stats.n_beats;
feature.median_hr = stats.median_hr;
feature.mean_hr = stats.mean_hr;
feature.max_hr = stats.max_hr;
feature.min_hr = stats.min_hr;
feature.max_rr = stats.max_rr;
feature.quality = stats.n_beats >= 2 && isfinite(stats.median_hr);
feature.baseline_quality_flag = ternary(feature.quality, 'usable', 'insufficient_beats');
feature.score = normalize_hr_score(feature, segment);
if ~feature.quality
    feature.unreliable_reason = 'insufficient_beats';
end
end

function segment = last_seconds(raw_signal, Fs, seconds)
raw_signal = raw_signal(:);
n = min(numel(raw_signal), round(seconds * Fs));
segment = raw_signal(end - n + 1:end);
end

function x = sanitize_signal(x)
x = double(x(:));
finite_mask = isfinite(x);
if ~any(finite_mask)
    x = zeros(size(x));
    return;
end
fill_value = median(x(finite_mask));
x(~finite_mask) = fill_value;
x = x - median(x);
scale = std(x);
if scale > eps
    x = x ./ scale;
end
end

function peaks = detect_peak_train(segment, Fs, use_abs_envelope)
min_distance = max(1, round(0.25 * Fs));
candidate_signal = segment - movmean(segment, max(3, round(0.6 * Fs)), ...
    'Endpoints', 'shrink');
if use_abs_envelope
    candidate_signal = abs(candidate_signal);
    peaks = local_maxima(candidate_signal, min_distance);
else
    pos_peaks = local_maxima(candidate_signal, min_distance);
    neg_peaks = local_maxima(-candidate_signal, min_distance);
    if numel(neg_peaks) > numel(pos_peaks)
        peaks = neg_peaks;
    else
        peaks = pos_peaks;
    end
end
end

function peaks = local_maxima(x, min_distance)
x = x(:);
if numel(x) < 3
    peaks = zeros(0, 1);
    return;
end
threshold = median(x) + 0.45 * std(x);
candidates = find(x(2:end-1) > x(1:end-2) & x(2:end-1) >= x(3:end)) + 1;
candidates = candidates(x(candidates) >= threshold);
if isempty(candidates)
    peaks = zeros(0, 1);
    return;
end
[~, order] = sort(x(candidates), 'descend');
selected = false(size(candidates));
for order_idx = 1:numel(order)
    candidate_idx = order(order_idx);
    candidate = candidates(candidate_idx);
    if ~any(abs(candidates(selected) - candidate) < min_distance)
        selected(candidate_idx) = true;
    end
end
peaks = sort(candidates(selected));
peaks = peaks(:);
end

function stats = summarize_peak_train(peaks, Fs)
stats = struct( ...
    'n_beats', numel(peaks), ...
    'median_hr', NaN, ...
    'mean_hr', NaN, ...
    'max_hr', NaN, ...
    'min_hr', NaN, ...
    'max_rr', NaN);
if numel(peaks) < 2
    return;
end
rr = diff(double(peaks)) ./ Fs;
valid_rr = rr(isfinite(rr) & rr > 0);
if isempty(valid_rr)
    return;
end
hr = 60 ./ valid_rr;
stats.median_hr = median(hr);
stats.mean_hr = mean(hr);
stats.max_hr = max(hr);
stats.min_hr = min(hr);
stats.max_rr = max(valid_rr);
end

function score = normalize_hr_score(feature, segment)
hr_score = NaN;
if isfinite(feature.median_hr)
    hr_score = max(0, min(1, abs(feature.median_hr - 70) / 140));
end
amp_score = max(0, min(1, std(segment)));
score = max([hr_score, amp_score], [], 'omitnan');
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
decision.decision_source = 'ported_kalidas_tamil_2015_logic_ml_original_svm';
decision.status = status;
decision.failure_reason = failure_reason;
decision.decision_rule_triggered = trigger;
decision.n_ecg_leads = features.n_ecg_leads;
decision.n_alarm_beats = max(beat_counts, [], 'omitnan');
decision.uncertainty_flag = ~strcmp(status, 'ok') || isempty(lead_scores);
decision.readiness_or_baseline_quality_flag = ternary(strcmp(status, 'ok'), ...
    'original_svm_ready', 'original_svm_guarded');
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
decision.migration_fidelity = 'ported_original_svm_models';
decision.modalities_used = char(strjoin(features.modalities_available, ','));
decision.diagnostics = struct( ...
    'alarm_type', char(cinc2015_normalize_alarm_type(alarm_type)), ...
    'true_label', get_field_or_default(record_context, 'true_label', ''), ...
    'feature_count', numel(lead_features), ...
    'model_sample_rate_hz', 250, ...
    'resample_note', resample_note);
decision.window_metadata = struct( ...
    'alarm_onset_sec', get_numeric_field(record_context, 'alarm_onset_sec', 300), ...
    'model_window_sec', [290 300], ...
    'retrospective_guard_sec', [300 320], ...
    'schema_reference', './specs/core/input_spec.md');
end

function provenance = threshold_provenance()
provenance = struct( ...
    'threshold_source', 'ported_kalidas_tamil_2015_logic_ml_original_models', ...
    'split_used_for_tuning', 'public_training_hand_selected_svm_examples', ...
    'schema_reference', './specs/core/input_spec.md');
end

function params = frozen_params()
params = struct( ...
    'model_files', {{ ...
        'asysPredictive_Model_St.mat', ...
        'bcardiaPredict_Model.mat', ...
        'tcardia_model.mat', ...
        'vfibPredict_Model.mat', ...
        'vtchPredictive_Model.mat', ...
        'svmStruct_ppg.mat'}}, ...
    'model_sample_rate_hz', 250, ...
    'asystole_low_activity_mv', 0.11, ...
    'asystole_ppg_interval_sec', 3.7, ...
    'bradycardia_bpm_threshold', 43, ...
    'tachycardia_bpm_threshold', 133, ...
    'vt_high_confidence_score', -1.1, ...
    'vf_high_confidence_score', -1.3, ...
    'schema_reference', './specs/core/input_spec.md');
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
    parts(idx) = sprintf('%s:%s:n=%d:hr=%.1f:score=%.3f', ...
        features(idx).lead_name, features(idx).modality, features(idx).n_beats, ...
        features(idx).median_hr, features(idx).score);
end
text = char(strjoin(parts, ';'));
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
    rows(idx).method_name = 'cinc2015_logic_ml';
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
    rows(idx).delta_score = feature.score;
    rows(idx).onset_score = decision.decision_score;
    rows(idx).sustain_score = feature.mean_hr;
    rows(idx).max_z_score = feature.max_hr;
    rows(idx).lead_state = feature.modality;
    rows(idx).max_anomaly = feature.score;
    rows(idx).anomaly_variability = feature.max_hr - feature.min_hr;
    rows(idx).fragmentation_score = feature.score;
    rows(idx).unreliable_reason = feature.unreliable_reason;
    rows(idx).baseline_quality_flag = feature.baseline_quality_flag;
end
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

function out = ternary(cond, a, b)
if cond
    out = a;
else
    out = b;
end
end
