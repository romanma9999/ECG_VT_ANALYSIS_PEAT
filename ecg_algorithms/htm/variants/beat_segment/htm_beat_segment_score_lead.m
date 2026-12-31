function [beat_scores, per_sample_scores, lead_data, lead_diagnostics] = htm_beat_segment_score_lead( ...
        lead_signal_raw, lead_name, threshold, Fs, beat_start_local, beat_end_local, policy_cfgs, htm_cfg)
% HTM_BEAT_SEGMENT_PROCESS_LEAD - Process one lead with beat-segment HTM encoding.
%
% Algorithm ownership:
%   Beat-segment HTM lead path selected by the common htm_run_record_leads loop.
%   record lead.
%
% Role in flow:
%   Converts one raw lead into HTM runtime input, maps shared beat boundaries
%   into the filtered HTM domain, encodes beat segments, scores those
%   segments, and optionally assembles canonical lead_data.
%
% Inputs and outputs:
%   lead_signal_raw is the quantized record lead. threshold and policy_cfgs
%   provide lead_data thresholds. beat_scores is B-by-1; per_sample_scores is
%   N-by-B after segment expansion; lead_data is empty unless configured.
%
% Algorithmic idea:
%   Divide each resampled beat into fixed beat-segment HTM segments, score segment
%   predictions, aggregate segments to beat scores, and expand segment
%   scores back to per-sample heatmap-compatible matrices.
%
% Invariants and side effects:
%   lead_data, when emitted, is validated by validate_lead_data_struct against
%   ./specs/core/input_spec.md before return. Native HTM segment execution is a
%   black-box dependency through htm_beat_segment_run_segments.
% MATLAB R2024b baseline.

% Stage 1: Prepare HTM runtime input and map beat boundaries to filtered domain.
lead_signal = double(lead_signal_raw(:));
runtime_input = prepare_htm_input_from_workspace( ...
    lead_name, lead_signal, Fs, 0, htm_cfg, beat_start_local, beat_end_local);
filtered_fs = double(Fs) / max(1, double(runtime_input.sampling));
[map_start, map_end] = map_boundaries_to_htm_domain( ...
    beat_start_local, beat_end_local, numel(runtime_input.filtered_signal), runtime_input.sampling);
normalization_params = htm_beat_segment_resolve_lead_normalization_params( ...
    runtime_input.filtered_signal, map_start, map_end, htm_cfg);

num_beats = numel(map_start);
profile = htm_beat_segment_profile();
num_samples_resampled = profile.samples_per_beat;
segments_per_beat = profile.segments_per_beat;
beat_scores = zeros(num_beats, 1);
per_sample_scores = zeros(num_samples_resampled, num_beats);
beat_duration_sec = zeros(num_beats, 1);
segment_active_idx_all = cell(num_beats * segments_per_beat, 1);
segment_scores_all = NaN(num_beats * segments_per_beat, 1);
predicted_set_size_all = NaN(num_beats * segments_per_beat, 1);
prediction_overlap_count_all = NaN(num_beats * segments_per_beat, 1);
segment_learn_committed_all = false(num_beats * segments_per_beat, 1);
    gate_cfg = htm_cfg.learning_gate;
preprocessing_diagnostics = normalize_preprocessing_diagnostics( ...
    runtime_input.preprocessing.diagnostics, num_beats, logical(gate_cfg.enabled));
beat_noise_score = compute_beat_noise_scores( ...
    runtime_input.raw_signal, runtime_input.filtered_signal, map_start, map_end);
learning_gate_diagnostics = create_learning_gate_diagnostics( ...
    num_beats, segments_per_beat, gate_cfg, beat_noise_score, ...
    preprocessing_diagnostics.baseline_wander_score);
if htm_cfg.return_lead_data_array
    beats_resampled = zeros(num_samples_resampled, num_beats);
else
    beats_resampled = [];
end

% Stage 2: Encode one beat at a time and score it through one continuous TM session.
[stream_ctx, exec_result] = start_stream_session(htm_cfg);
if ~exec_result.ok
    throw_htm_beat_segment_execution_failed(lead_name, exec_result.stdout, htm_cfg.exec_output_excerpt_chars);
end

stream_open = true;
try
    for b = 1:num_beats
        [beat_resampled, beat_segment_active_idx, beat_duration_sec(b)] = htm_beat_segment_encode_beats( ...
            runtime_input.filtered_signal, filtered_fs, map_start(b), map_end(b), htm_cfg, normalization_params);
        if htm_cfg.return_lead_data_array
            beats_resampled(:, b) = beat_resampled;
        end

        learn_during_score = ~logical(gate_cfg.enabled);
        [beat_segment_scores, stream_ctx, exec_result, segment_diagnostics] = score_stream_segments( ...
            stream_ctx, beat_segment_active_idx, htm_cfg, learn_during_score);
        if ~exec_result.ok
            finish_stream_session(stream_ctx);
            stream_open = false;
            throw_htm_beat_segment_execution_failed(lead_name, exec_result.stdout, htm_cfg.exec_output_excerpt_chars);
        end

        beat_segment_scores = reshape(beat_segment_scores, segments_per_beat, 1);
        segment_range = (b - 1) * segments_per_beat + (1:segments_per_beat);
        segment_active_idx_all(segment_range) = beat_segment_active_idx(:);
        segment_scores_all(segment_range) = beat_segment_scores;
        predicted_set_size_all(segment_range) = double(segment_diagnostics.predicted_set_size(:));
        prediction_overlap_count_all(segment_range) = double(segment_diagnostics.prediction_overlap_count(:));
        beat_scores(b) = aggregate_segment_scores(beat_segment_scores, htm_cfg.beat_segment.beat_aggregation);
        per_sample_scores(:, b) = expand_segment_scores(beat_segment_scores, profile);

        gate_decision = evaluate_learning_gate( ...
            gate_cfg, beat_noise_score(b), preprocessing_diagnostics.baseline_wander_score(b), beat_scores(b));
        segment_learn_committed = repmat(logical(gate_decision.learn_committed), segments_per_beat, 1);
        if logical(gate_cfg.enabled) && gate_decision.learn_committed
            [stream_ctx, exec_result] = learn_stream_segments(stream_ctx, beat_segment_active_idx, htm_cfg);
            if ~exec_result.ok
                finish_stream_session(stream_ctx);
                stream_open = false;
                throw_htm_beat_segment_execution_failed(lead_name, exec_result.stdout, htm_cfg.exec_output_excerpt_chars);
            end
        elseif ~logical(gate_cfg.enabled)
            segment_learn_committed = logical(segment_diagnostics.learn_committed(:));
        end
        segment_learn_committed_all(segment_range) = segment_learn_committed;
        learning_gate_diagnostics = record_learning_gate_decision( ...
            learning_gate_diagnostics, b, segment_range, gate_decision, segment_learn_committed);
    end
catch ME
    if stream_open
        finish_stream_session(stream_ctx);
    end
    rethrow(ME);
end

exec_result = finish_stream_session(stream_ctx);
if ~exec_result.ok
    throw_htm_beat_segment_execution_failed(lead_name, exec_result.stdout, htm_cfg.exec_output_excerpt_chars);
end

% Stage 3: Optionally assemble and validate canonical lead_data per ./specs/core/input_spec.md.
lead_data = struct([]);
if htm_cfg.return_lead_data_array
    lead_data = assemble_lead_data( ...
        runtime_input.raw_signal, runtime_input.filtered_signal, filtered_fs, ...
        map_start, map_end, beats_resampled, per_sample_scores, beat_scores, ...
        beat_duration_sec, beat_noise_score, threshold, policy_cfgs(1).sample_anomaly_threshold, lead_name, htm_cfg);
    validate_lead_data_struct(lead_data);
end
lead_diagnostics = assemble_lead_diagnostics( ...
    lead_name, segment_active_idx_all, segment_scores_all, predicted_set_size_all, ...
    prediction_overlap_count_all, segment_learn_committed_all, segments_per_beat, ...
    preprocessing_diagnostics, learning_gate_diagnostics);
end

function [stream_ctx, exec_result] = start_stream_session(htm_cfg)
% START_STREAM_SESSION - Start runner lifecycle while preserving compact failure output.
try
    [stream_ctx, exec_result] = htm_beat_segment_run_segments('start', htm_cfg);
catch ME
    stream_ctx = [];
    exec_result = exception_to_process_exec_result(ME);
end
end

function [segment_scores, stream_ctx, exec_result, segment_diagnostics] = score_stream_segments(stream_ctx, segment_active_idx, htm_cfg, learn_enabled)
% SCORE_STREAM_SEGMENTS - Score one beat's 25 segments through the open runner.
if nargin < 4 || isempty(learn_enabled)
    learn_enabled = true;
end
try
    [segment_scores, stream_ctx, exec_result, segment_diagnostics] = ...
        htm_beat_segment_run_segments('score', stream_ctx, segment_active_idx, htm_cfg, learn_enabled);
catch ME
    segment_scores = [];
    exec_result = exception_to_process_exec_result(ME);
    segment_diagnostics = struct( ...
        'active_count', zeros(0, 1), ...
        'predicted_set_size', zeros(0, 1), ...
        'prediction_overlap_count', zeros(0, 1), ...
        'learn_committed', false(0, 1));
end
end

function [stream_ctx, exec_result] = learn_stream_segments(stream_ctx, segment_active_idx, htm_cfg)
% LEARN_STREAM_SEGMENTS - Commit one scored beat's segments to the open runner.
try
    [stream_ctx, exec_result] = htm_beat_segment_run_segments('learn', stream_ctx, segment_active_idx, htm_cfg);
catch ME
    exec_result = exception_to_process_exec_result(ME);
end
end

function exec_result = finish_stream_session(stream_ctx)
% FINISH_STREAM_SESSION - Cleanup one streaming context and return compact runner status.
try
    exec_result = htm_beat_segment_run_segments('finish', stream_ctx);
catch ME
    exec_result = exception_to_process_exec_result(ME);
end
end

function exec_result = exception_to_process_exec_result(ME)
% EXCEPTION_TO_PROCESS_EXEC_RESULT - Normalize runner lifecycle exceptions for compact reporting.
exec_result = struct( ...
    'ok', false, ...
    'exit_code', 1, ...
    'timed_out', false, ...
    'stdout', sprintf('backend=matlab-native\nstatus=error\nerror_id=%s\n%s\n', ...
        char(string(ME.identifier)), ME.getReport('extended', 'hyperlinks', 'off')), ...
    'stderr', ME.message, ...
    'elapsed_seconds', 0);
end

function scores = aggregate_segment_scores(segment_scores, method)
% AGGREGATE_SEGMENT_SCORES - Support aggregate segment scores within the ECG algorithm implementation.
method = lower(char(string(method)));
switch method
    case 'mean'
        scores = mean(segment_scores, 1).';
    case 'max'
        scores = max(segment_scores, [], 1).';
    case 'p95'
        scores = prctile(segment_scores, 95, 1).';
    otherwise
        error('htm_beat_segment_process_lead:BadBeatAggregation', ...
            'Unsupported htm_beat_segment beat aggregation method: %s', method);
end
scores = round(min(max(scores, 0), 1), 6);
end

function per_sample_scores = expand_segment_scores(segment_scores, profile)
% EXPAND_SEGMENT_SCORES - Support expand segment scores within the ECG algorithm implementation.
per_sample_scores = repelem(segment_scores, profile.samples_per_segment, 1);
per_sample_scores = min(max(per_sample_scores, 0), 1);
end

function lead_data = assemble_lead_data( ...
        raw_signal, filtered_signal, filtered_fs, beat_start_idx, beat_end_idx, beats_resampled, ...
        per_sample_scores, beat_scores, beat_duration_sec, beat_noise_score, ...
        threshold, sample_threshold, lead_name, htm_cfg)
% ASSEMBLE_LEAD_DATA - Support assemble lead data within the ECG algorithm implementation.
lead_data = struct( ...
    'raw_signal', double(raw_signal(:)), ...
    'filtered_signal', double(filtered_signal(:)), ...
    'fs', filtered_fs, ...
    'beat_start_idx', double(beat_start_idx(:)), ...
    'beat_end_idx', double(beat_end_idx(:)), ...
    'beats_resampled', double(beats_resampled), ...
    'per_beat_anom', double(beat_scores(:)), ...
    'per_sample_anom', double(per_sample_scores), ...
    'beat_anomaly_threshold', double(threshold), ...
    'sample_anom_threshold', double(sample_threshold), ...
    'beat_duration_sec', double(beat_duration_sec(:)), ...
    'beat_noise_score', double(beat_noise_score(:)), ...
    'lead_name', upper(string(lead_name)), ...
    'record_sample_step', max(1, round(double(htm_cfg.sampling))));
end

function lead_diagnostics = assemble_lead_diagnostics( ...
        lead_name, segment_active_idx, segment_scores, predicted_set_size, ...
        prediction_overlap_count, segment_learn_committed, segments_per_beat, ...
        preprocessing_diagnostics, learning_gate_diagnostics)
% ASSEMBLE_LEAD_DIAGNOSTICS - Persist B0-C1000 SDR diagnostics into record logs.
% Reference: ./specs/core/input_spec.md and ./specs/core/error_handling_rules.md.
profile = htm_beat_segment_profile();
total_bits = profile.sdr_width;
active_bits_expected = profile.active_bits;
active_counts = count_active_bits(segment_active_idx);
if any(active_counts ~= active_bits_expected)
    error('htm_beat_segment_process_lead:BadActiveBits', ...
        'Each beat-segment SDR must match the fixed profile active-bit geometry.');
end

lead_diagnostics = struct( ...
    'lead_name', upper(string(lead_name)), ...
    'branch_name', "B0-C1000", ...
    'total_bits', total_bits, ...
    'active_bits_expected', active_bits_expected, ...
    'segments_per_beat', double(segments_per_beat), ...
    'segment_count', numel(segment_active_idx), ...
    'segment_active_idx', {segment_active_idx(:)}, ...
    'active_count', active_counts(:), ...
    'segment_score', double(segment_scores(:)), ...
    'predicted_set_size', double(predicted_set_size(:)), ...
    'prediction_overlap_count', double(prediction_overlap_count(:)), ...
    'segment_learn_committed', logical(segment_learn_committed(:)), ...
    'preprocessing', preprocessing_diagnostics, ...
    'learning_gate', learning_gate_diagnostics);
end

function diagnostics = normalize_preprocessing_diagnostics(diagnostics, num_beats, gate_required)
% NORMALIZE_PREPROCESSING_DIAGNOSTICS - Validate beat-aligned baseline metrics.
fields = {'baseline_rms', 'baseline_peak_to_peak', 'baseline_slope', ...
    'baseline_power', 'signal_power', 'baseline_power_ratio', 'baseline_wander_score'};
if isempty(diagnostics) || ~isstruct(diagnostics)
    if gate_required
        error('htm_beat_segment_process_lead:MissingPreprocessingDiagnostics', ...
            'beat-segment HTM preprocessing diagnostics are required when learning_gate.enabled is true.');
    end
    diagnostics = empty_preprocessing_diagnostics(num_beats);
    return;
end

for idx = 1:numel(fields)
    field_name = fields{idx};
    if ~isfield(diagnostics, field_name) || isempty(diagnostics.(field_name))
        if gate_required
            error('htm_beat_segment_process_lead:MissingPreprocessingDiagnostics', ...
                'beat-segment HTM preprocessing diagnostics missing %s.', field_name);
        end
        diagnostics.(field_name) = zeros(num_beats, 1);
        continue;
    end
    values = double(diagnostics.(field_name)(:));
    if numel(values) ~= num_beats || any(~isfinite(values))
        error('htm_beat_segment_process_lead:BadPreprocessingDiagnostics', ...
            'beat-segment HTM preprocessing diagnostics.%s must be a finite B-by-1 vector.', field_name);
    end
    diagnostics.(field_name) = values;
end
if isfield(diagnostics, 'sample_count') && ~isempty(diagnostics.sample_count)
    diagnostics.sample_count = double(diagnostics.sample_count(:));
end
diagnostics.is_beat_aligned = true;
end

function diagnostics = empty_preprocessing_diagnostics(num_beats)
diagnostics = struct( ...
    'baseline_rms', zeros(num_beats, 1), ...
    'baseline_peak_to_peak', zeros(num_beats, 1), ...
    'baseline_slope', zeros(num_beats, 1), ...
    'baseline_power', zeros(num_beats, 1), ...
    'signal_power', zeros(num_beats, 1), ...
    'baseline_power_ratio', zeros(num_beats, 1), ...
    'baseline_wander_score', zeros(num_beats, 1), ...
    'sample_count', zeros(num_beats, 1), ...
    'is_beat_aligned', true);
end

function beat_noise_score = compute_beat_noise_scores(raw_signal, filtered_signal, map_start, map_end)
% COMPUTE_BEAT_NOISE_SCORES - Finite SNR-style score per mapped beat-segment HTM beat.
raw_signal = double(raw_signal(:));
filtered_signal = double(filtered_signal(:));
map_start = double(map_start(:));
map_end = double(map_end(:));
if numel(raw_signal) ~= numel(filtered_signal)
    error('htm_beat_segment_process_lead:BadLearningGateSignals', ...
        'beat-segment HTM learning gate raw and filtered signals must have matching lengths.');
end
if numel(map_start) ~= numel(map_end) || ...
        any(map_start < 1 | map_end < map_start | map_end > numel(filtered_signal))
    error('htm_beat_segment_process_lead:BadLearningGateMap', ...
        'beat-segment HTM learning gate beat map must be aligned to filtered_signal bounds.');
end

num_beats = numel(map_start);
beat_noise_score = zeros(num_beats, 1);
for beat_idx = 1:num_beats
    idx = map_start(beat_idx):map_end(beat_idx);
    signal_rms = sqrt(mean(filtered_signal(idx) .^ 2));
    noise_rms = sqrt(mean((raw_signal(idx) - filtered_signal(idx)) .^ 2));
    if signal_rms == 0 && noise_rms == 0
        score = 0;
    else
        score = 20 * log10(max(signal_rms, eps) / max(noise_rms, eps));
    end
    if ~isfinite(score)
        score = 0;
    end
    beat_noise_score(beat_idx) = score;
end
end

function diagnostics = create_learning_gate_diagnostics( ...
        num_beats, segments_per_beat, gate_cfg, beat_noise_score, baseline_wander_score)
% CREATE_LEARNING_GATE_DIAGNOSTICS - Initialize beat-segment HTM beat/segment gate state.
segment_mapped_to_beat = repelem((1:num_beats).', segments_per_beat);
diagnostics = struct( ...
    'enabled', repmat(logical(gate_cfg.enabled), num_beats, 1), ...
    'passed', true(num_beats, 1), ...
    'static_passed', true(num_beats, 1), ...
    'learn_committed', false(num_beats, 1), ...
    'beat_noise_score', double(beat_noise_score(:)), ...
    'baseline_wander_score', double(baseline_wander_score(:)), ...
    'beat_anomaly_score', zeros(num_beats, 1), ...
    'reason', strings(num_beats, 1), ...
    'beat_noise_score_threshold', repmat(gate_cfg.beat_noise_score_threshold, num_beats, 1), ...
    'baseline_wander_score_threshold', repmat(gate_cfg.baseline_wander_score_threshold, num_beats, 1), ...
    'anomaly_update_threshold', repmat(gate_cfg.anomaly_update_threshold, num_beats, 1), ...
    'beat_noise_score_comparator', strings(num_beats, 1), ...
    'baseline_wander_score_comparator', strings(num_beats, 1), ...
    'anomaly_update_comparator', strings(num_beats, 1), ...
    'segment_mapped_to_beat', segment_mapped_to_beat(:), ...
    'segment_learn_committed', false(numel(segment_mapped_to_beat), 1));
diagnostics.beat_noise_score_comparator(:) = string(gate_cfg.beat_noise_score_comparator);
diagnostics.baseline_wander_score_comparator(:) = string(gate_cfg.baseline_wander_score_comparator);
diagnostics.anomaly_update_comparator(:) = string(gate_cfg.anomaly_update_comparator);
if logical(gate_cfg.enabled)
    diagnostics.reason(:) = "pending";
else
    diagnostics.reason(:) = "disabled";
end
end

function diagnostics = record_learning_gate_decision( ...
        diagnostics, beat_idx, segment_range, decision, segment_learn_committed)
% RECORD_LEARNING_GATE_DECISION - Persist one beat-segment HTM beat gate decision.
diagnostics.passed(beat_idx) = decision.passed;
diagnostics.static_passed(beat_idx) = decision.static_passed;
diagnostics.learn_committed(beat_idx) = decision.learn_committed;
diagnostics.beat_anomaly_score(beat_idx) = decision.beat_anomaly_score;
diagnostics.reason(beat_idx) = decision.reason;
diagnostics.segment_learn_committed(segment_range) = logical(segment_learn_committed(:));
end

function decision = evaluate_learning_gate(gate_cfg, beat_noise_score, baseline_wander_score, beat_anomaly_score)
% EVALUATE_LEARNING_GATE - Apply explicit score-before-learn comparator policy.
if ~logical(gate_cfg.enabled)
    decision = struct( ...
        'passed', true, ...
        'static_passed', true, ...
        'learn_committed', true, ...
        'beat_noise_score', double(beat_noise_score), ...
        'baseline_wander_score', double(baseline_wander_score), ...
        'beat_anomaly_score', double(beat_anomaly_score), ...
        'reason', "disabled");
    return;
end

noise_ok = compare_gate_metric(beat_noise_score, ...
    gate_cfg.beat_noise_score_threshold, gate_cfg.beat_noise_score_comparator);
baseline_ok = compare_gate_metric(baseline_wander_score, ...
    gate_cfg.baseline_wander_score_threshold, gate_cfg.baseline_wander_score_comparator);
anomaly_ok = compare_gate_metric(beat_anomaly_score, ...
    gate_cfg.anomaly_update_threshold, gate_cfg.anomaly_update_comparator);
static_passed = noise_ok && baseline_ok;
passed = static_passed && anomaly_ok;

if passed
    reason = "passed";
else
    failed = strings(0, 1);
    if ~noise_ok
        failed(end + 1, 1) = "beat_noise_score";
    end
    if ~baseline_ok
        failed(end + 1, 1) = "baseline_wander_score";
    end
    if static_passed && ~anomaly_ok
        failed(end + 1, 1) = "anomaly_score";
    end
    reason = "failed:" + strjoin(cellstr(failed), ",");
end

decision = struct( ...
    'passed', passed, ...
    'static_passed', static_passed, ...
    'learn_committed', passed, ...
    'beat_noise_score', double(beat_noise_score), ...
    'baseline_wander_score', double(baseline_wander_score), ...
    'beat_anomaly_score', double(beat_anomaly_score), ...
    'reason', reason);
end

function tf = compare_gate_metric(value, threshold, comparator)
% COMPARE_GATE_METRIC - Apply shared learning-gate comparator semantics.
switch char(string(comparator))
    case '<'
        tf = value < threshold;
    case '<='
        tf = value <= threshold;
    case '>'
        tf = value > threshold;
    case '>='
        tf = value >= threshold;
    otherwise
        error('htm_beat_segment_process_lead:BadLearningGateComparator', ...
            'learning gate comparator must be one of: <, <=, >, >=.');
end
end

function active_counts = count_active_bits(segment_active_idx)
active_counts = zeros(numel(segment_active_idx), 1);
for idx = 1:numel(segment_active_idx)
    active_counts(idx) = numel(segment_active_idx{idx});
end
end

function throw_htm_beat_segment_execution_failed(lead_name, stdout_text, excerpt_chars)
% THROW_HTM_BEAT_SEGMENT_EXECUTION_FAILED Report a guarded native segment failure.
out_excerpt = clip_text(stdout_text, excerpt_chars);
error('htm_beat_segment_process_lead:HTMExecutionFailed', ...
    'htm_beat_segment execution failed (lead=%s). Output: %s', char(lead_name), out_excerpt);
end
