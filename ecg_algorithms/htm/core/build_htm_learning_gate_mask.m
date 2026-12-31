function [learn_mask, diagnostics] = build_htm_learning_gate_mask(input_data, map_start, map_end, htm_cfg)
% BUILD_HTM_LEARNING_GATE_MASK - Derive HTM sample learning eligibility.
% Reference: ./specs/core/input_spec.md
% MATLAB R2024b baseline.
%
% Samples outside mapped beat ranges are always scored. When the learning
% gate is enabled, they are not learned; when disabled, the legacy all-sample
% learning behavior is preserved.

filtered_signal = double(input_data.filtered_signal(:));
raw_signal = double(input_data.raw_signal(:));
n_samples = numel(filtered_signal);
map_start = double(map_start(:));
map_end = double(map_end(:));
if numel(map_start) ~= numel(map_end) || ...
        any(map_start < 1 | map_end < map_start | map_end > n_samples)
    error('htm_ecg_record_process:BadLearningGateMap', ...
        'HTM learning gate beat map must be aligned to filtered_signal bounds.');
end

gate_cfg = htm_cfg.learning_gate;
num_beats = numel(map_start);
beat_noise_score = compute_beat_noise_scores(raw_signal, filtered_signal, map_start, map_end);
baseline_wander_score = resolve_baseline_wander_score(input_data, num_beats, logical(gate_cfg.enabled));

sample_mapped_to_beat = zeros(n_samples, 1);
for beat_idx = 1:num_beats
    sample_mapped_to_beat(map_start(beat_idx):map_end(beat_idx)) = beat_idx;
end

learn_mask = true(n_samples, 1);
static_passed = true(num_beats, 1);
reason = strings(num_beats, 1);
if logical(gate_cfg.enabled)
    learn_mask(:) = false;
    noise_ok = compare_gate_vector(beat_noise_score, gate_cfg.beat_noise_score_threshold, ...
        gate_cfg.beat_noise_score_comparator);
    baseline_ok = compare_gate_vector(baseline_wander_score, ...
        gate_cfg.baseline_wander_score_threshold, gate_cfg.baseline_wander_score_comparator);
    static_passed = noise_ok & baseline_ok;
    for beat_idx = 1:num_beats
        if static_passed(beat_idx)
            reason(beat_idx) = "passed";
            learn_mask(map_start(beat_idx):map_end(beat_idx)) = true;
        else
            failed = strings(0, 1);
            if ~noise_ok(beat_idx)
                failed(end + 1, 1) = "beat_noise_score"; %#ok<AGROW>
            end
            if ~baseline_ok(beat_idx)
                failed(end + 1, 1) = "baseline_wander_score"; %#ok<AGROW>
            end
            reason(beat_idx) = "failed:" + strjoin(cellstr(failed), ",");
        end
    end
else
    reason(:) = "disabled";
end

diagnostics = struct( ...
    'enabled', repmat(logical(gate_cfg.enabled), num_beats, 1), ...
    'passed', static_passed(:), ...
    'static_passed', static_passed(:), ...
    'learn_committed', false(num_beats, 1), ...
    'beat_noise_score', beat_noise_score(:), ...
    'baseline_wander_score', baseline_wander_score(:), ...
    'beat_anomaly_score', zeros(num_beats, 1), ...
    'reason', reason(:), ...
    'beat_noise_score_threshold', repmat(gate_cfg.beat_noise_score_threshold, num_beats, 1), ...
    'baseline_wander_score_threshold', repmat(gate_cfg.baseline_wander_score_threshold, num_beats, 1), ...
    'anomaly_update_threshold', repmat(gate_cfg.anomaly_update_threshold, num_beats, 1), ...
    'beat_noise_score_comparator', strings(num_beats, 1), ...
    'baseline_wander_score_comparator', strings(num_beats, 1), ...
    'anomaly_update_comparator', strings(num_beats, 1), ...
    'sample_learn_mask', learn_mask(:), ...
    'sample_mapped_to_beat', sample_mapped_to_beat(:), ...
    'sample_anomaly_score', zeros(n_samples, 1), ...
    'sample_anomaly_passed', false(n_samples, 1), ...
    'sample_learn_committed', false(n_samples, 1), ...
    'outside_mapped_samples_learn_when_enabled', false);

diagnostics.beat_noise_score_comparator(:) = string(gate_cfg.beat_noise_score_comparator);
diagnostics.baseline_wander_score_comparator(:) = string(gate_cfg.baseline_wander_score_comparator);
diagnostics.anomaly_update_comparator(:) = string(gate_cfg.anomaly_update_comparator);
end

function beat_noise_score = compute_beat_noise_scores(raw_signal, filtered_signal, map_start, map_end)
% COMPUTE_BEAT_NOISE_SCORES - Finite SNR-style score per mapped HTM beat.
num_beats = numel(map_start);
beat_noise_score = zeros(num_beats, 1);
for beat_idx = 1:num_beats
    idx = map_start(beat_idx):map_end(beat_idx);
    signal_rms = sqrt(mean(filtered_signal(idx).^2));
    noise_rms = sqrt(mean((raw_signal(idx) - filtered_signal(idx)).^2));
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

function baseline_wander_score = resolve_baseline_wander_score(input_data, num_beats, gate_required)
% RESOLVE_BASELINE_WANDER_SCORE - Read finite beat-aligned preprocessing diagnostics.
baseline_wander_score = zeros(num_beats, 1);
if ~isfield(input_data, 'preprocessing') || ~isstruct(input_data.preprocessing) || ...
        ~isfield(input_data.preprocessing, 'diagnostics') || ...
        ~isstruct(input_data.preprocessing.diagnostics) || ...
        ~isfield(input_data.preprocessing.diagnostics, 'baseline_wander_score') || ...
        isempty(input_data.preprocessing.diagnostics.baseline_wander_score)
    if gate_required
        error('htm_ecg_record_process:MissingPreprocessingDiagnostics', ...
            'HTM preprocessing baseline diagnostics are required when learning_gate.enabled is true.');
    end
    return;
end

values = double(input_data.preprocessing.diagnostics.baseline_wander_score(:));
if numel(values) ~= num_beats || any(~isfinite(values))
    error('htm_ecg_record_process:BadPreprocessingDiagnostics', ...
        'HTM preprocessing diagnostics.baseline_wander_score must be a finite B-by-1 vector.');
end
baseline_wander_score = values;
end

function tf = compare_gate_vector(values, threshold, comparator)
% COMPARE_GATE_VECTOR - Apply shared learning-gate comparator semantics.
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
