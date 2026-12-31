function [branch_result, lead_data] = htm_sample_stream_process_lead(context, htm_cfg, resolved_variant)
% HTM_SAMPLE_STREAM_PROCESS_LEAD Run continuous sample-stream HTM scoring.
% Reference: ./specs/core/input_spec.md

lead_signal = double(context.lead_signal_raw(:));
runtime_input = prepare_htm_input_from_workspace( ...
    context.lead_name, lead_signal, context.Fs, context.training_endpoint_raw, ...
    htm_cfg, context.beat_start, context.beat_end);
[learn_mask, diagnostics] = build_htm_learning_gate_mask( ...
    runtime_input, context.map_start, context.map_end, htm_cfg);
runtime_input.learn_mask = learn_mask;
[exec_result, runner_out] = run_htm_matlab_backend(runtime_input, htm_cfg);

if exec_result.timed_out || ~exec_result.ok
    throw_backend_execution_failed(context.lead_name, exec_result.exit_code, ...
        exec_result.stdout, htm_cfg.exec_output_excerpt_chars);
end

raw_scores = double(runner_out.anomaly_score(:));
score_sources = build_sample_stream_score_sources( ...
    runner_out, context.score_source_ids, context.Fs, runtime_input.sampling);
sample_scores = get_selected_source_values(score_sources, context.primary_score_source);
beat_scores = map_sample_to_beat_scores( ...
    sample_scores, context.map_start, context.map_end, ...
    htm_cfg.sample_to_beat_aggregation);
per_sample_scores = extract_per_sample_anom( ...
    context.map_start, context.map_end, sample_scores, ...
    htm_cfg.lead_data_resample_points);
diagnostics = finalize_learning_gate_diagnostics( ...
    diagnostics, raw_scores, map_sample_to_beat_scores( ...
        raw_scores, context.map_start, context.map_end, ...
        htm_cfg.sample_to_beat_aggregation), runtime_input.training_count, htm_cfg);

boundary_identity = struct( ...
    'beat_start', context.beat_start(:), ...
    'beat_end', context.beat_end(:), ...
    'sample_start', context.map_start(:), ...
    'sample_end', context.map_end(:));
alignment = struct( ...
    'sample_grid_length', numel(sample_scores), ...
    'sample_domain', 'sample_stream', ...
    'shared_beat_grid', true);
branch_result = resolved_variant.result_contract('create', ...
    resolved_variant.variant, resolved_variant.config_hash, beat_scores, ...
    per_sample_scores, diagnostics, boundary_identity, alignment, score_sources);

lead_data = struct([]);
if htm_cfg.return_lead_data_array
    filtered_fs = double(context.Fs) / max(1, double(runtime_input.sampling));
    plot_ctx = struct( ...
        'raw_signal', runtime_input.raw_signal, ...
        'filtered_signal', runtime_input.filtered_signal, ...
        'filtered_fs', filtered_fs, ...
        'beat_start_idx', context.map_start, ...
        'beat_end_idx', context.map_end);
    lead_data = build_optional_lead_data( ...
        runtime_input.raw_signal, context.Fs, context.lead_name, ...
        context.beat_start, context.beat_end, beat_scores, per_sample_scores, ...
        context.policy_cfgs, htm_cfg, plot_ctx, diagnostics);
end
end

function sources = build_sample_stream_score_sources( ...
        runner_out, source_ids, fs, sampling)
source_ids = cellstr(string(source_ids));
source_template = struct( ...
    'source_id', '', ...
    'input_domain', 'sample_stream', ...
    'values', [], ...
    'alignment', struct(), ...
    'diagnostics', struct());
sources = repmat(source_template, 1, numel(source_ids));
for source_idx = 1:numel(source_ids)
    source_id = char(string(source_ids{source_idx}));
    switch source_id
        case 'raw_anomaly'
            values = double(runner_out.anomaly_score(:));
        case 'anomaly_likelihood'
            if ~isfield(runner_out, 'anomaly_likelihood') || ...
                    isempty(runner_out.anomaly_likelihood)
                error('htm_ecg_record_process:MissingScoreSource', ...
                    'Sample-stream HTM did not emit requested anomaly_likelihood values.');
            end
            values = double(runner_out.anomaly_likelihood(:));
        otherwise
            error('htm_ecg_record_process:UnsupportedScoreSource', ...
                'Unsupported HTM score source: %s.', source_id);
    end
    filtered_fs = double(fs) / max(1, double(sampling));
    sources(source_idx) = struct( ...
        'source_id', source_id, ...
        'input_domain', 'sample_stream', ...
        'values', values, ...
        'alignment', struct('time_sec', (0:numel(values) - 1).' / filtered_fs), ...
        'diagnostics', struct( ...
            'primitive_kind', source_id, ...
            'tm_execution_count', 1));
end
end

function values = get_selected_source_values(sources, source_id)
match = strcmp({sources.source_id}, char(string(source_id)));
if nnz(match) ~= 1
    error('htm_ecg_record_process:MissingPrimaryScoreSource', ...
        'Primary HTM score source %s was not retained.', char(string(source_id)));
end
values = sources(match).values;
end

function throw_backend_execution_failed(lead_name, exit_code, stdout_text, excerpt_chars)
out_excerpt = clip_text(stdout_text, excerpt_chars);
error('htm_ecg_record_process:HTMExecutionFailed', ...
    'HTM matlab execution failed (lead=%s, exit=%d). Output: %s', ...
    char(lead_name), exit_code, out_excerpt);
end

function per_sample = extract_per_sample_anom(map_start, map_end, sample_scores, target_points)
N = double(target_points);
B = numel(map_start);
per_sample = zeros(N, B);
for b = 1:B
    seg_anom = sample_scores(map_start(b):map_end(b));
    per_sample(:, b) = resample_htm_segment_scores(seg_anom, N);
end
per_sample = min(max(per_sample, 0), 1);
end

function diagnostics = finalize_learning_gate_diagnostics( ...
        diagnostics, sample_scores, beat_scores, training_count, htm_cfg)
gate_cfg = htm_cfg.learning_gate;
sample_scores = double(sample_scores(:));
sample_idx = (1:numel(sample_scores)).';
if strcmpi(htm_cfg.learn_type, 'train_only')
    learn_type_mask = sample_idx <= double(training_count);
else
    learn_type_mask = true(numel(sample_scores), 1);
end

sample_anomaly_passed = compare_gate_vector(sample_scores, ...
    gate_cfg.anomaly_update_threshold, gate_cfg.anomaly_update_comparator);
if logical(gate_cfg.enabled)
    sample_learn_committed = logical(diagnostics.sample_learn_mask(:)) & ...
        learn_type_mask & sample_anomaly_passed;
else
    sample_anomaly_passed(:) = true;
    sample_learn_committed = learn_type_mask;
end

diagnostics.sample_anomaly_score = sample_scores;
diagnostics.sample_anomaly_passed = sample_anomaly_passed;
diagnostics.sample_learn_committed = sample_learn_committed;
diagnostics.beat_anomaly_score = double(beat_scores(:));

for beat_idx = 1:numel(diagnostics.passed)
    beat_sample_mask = diagnostics.sample_mapped_to_beat == beat_idx;
    diagnostics.learn_committed(beat_idx) = any(sample_learn_committed(beat_sample_mask));
    if logical(gate_cfg.enabled)
        anomaly_ok = any(sample_anomaly_passed(beat_sample_mask));
        diagnostics.passed(beat_idx) = diagnostics.static_passed(beat_idx) && anomaly_ok;
        if diagnostics.static_passed(beat_idx) && ~anomaly_ok
            diagnostics.reason(beat_idx) = "failed:anomaly_score";
        end
    end
end
end

function tf = compare_gate_vector(values, threshold, comparator)
switch char(string(comparator))
    case '<'
        tf = values < threshold;
    case '<='
        tf = values <= threshold;
    case '>'
        tf = values > threshold;
    case '>='
        tf = values >= threshold;
    otherwise
        error('htm_ecg_record_process:BadLearningGateComparator', ...
            'learning gate comparator must be one of: <, <=, >, >=.');
end
end
