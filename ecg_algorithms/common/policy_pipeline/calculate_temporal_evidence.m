function evidence = calculate_temporal_evidence(anomaly_result, options)
% CALCULATE_TEMPORAL_EVIDENCE Compute duration-aware half-open evidence.
% Reference: ./specs/core/input_spec.md and ./specs/core/error_handling_rules.md.
% MATLAB R2024b baseline.

anomaly_result = validate_anomaly_decision_result(anomaly_result);
if nargin < 2 || ~isstruct(options) || ~isscalar(options)
    error('calculate_temporal_evidence:InvalidOptions', ...
        'options must be a scalar struct containing fs.');
end
per_lead = double(anomaly_result.per_lead_beat_anomaly);
if isempty(per_lead)
    error('calculate_temporal_evidence:MissingPerLeadScores', ...
        'temporal_multilead evidence requires per_lead_scores capability.');
end
options = normalize_options(options, anomaly_result);

beat_start_sec = (double(anomaly_result.beat_start_idx(:)) - 1) ./ options.fs;
beat_end_sec = double(anomaly_result.beat_end_idx(:)) ./ options.fs;
overlap_start = max(beat_start_sec, options.window_start_sec);
overlap_end = min(beat_end_sec, options.window_end_sec);
overlap_duration = max(0, overlap_end - overlap_start);
active = overlap_duration > 0;
if ~any(active)
    error('calculate_temporal_evidence:EmptyDecisionWindow', ...
        'No beat interval overlaps the configured decision window.');
end

lead_count = size(per_lead, 2);
per_lead_score = zeros(1, lead_count);
high_fraction = zeros(1, lead_count);
longest_high_run = zeros(1, lead_count);
score_quantile = zeros(1, lead_count);
high_mask = per_lead >= options.high_threshold;
denominator = sum(overlap_duration(active));
for lead_idx = 1:lead_count
    scores = per_lead(active, lead_idx);
    durations = overlap_duration(active);
    per_lead_score(lead_idx) = sum(scores .* durations) / denominator;
    high_fraction(lead_idx) = sum(durations(high_mask(active, lead_idx))) / denominator;
    longest_high_run(lead_idx) = longest_run(overlap_start(active), ...
        overlap_end(active), high_mask(active, lead_idx), options.allowed_gap_sec);
    score_quantile(lead_idx) = weighted_quantile(scores, durations, options.score_quantile);
end

support = sum(high_mask, 2);
concurrent_fraction = max(support(active)) / lead_count;
agreement_duration = sum(overlap_duration(active & support >= options.min_agreeing_leads));
aggregate = aggregate_record_decision_scores(per_lead_score, ...
    options.record_aggregation, options.record_quorum);

evidence = struct( ...
    'schema_version', 'temporal_evidence.v1', ...
    'interval_convention', 'half_open', ...
    'fs', options.fs, ...
    'decision_window_sec', [options.window_start_sec, options.window_end_sec], ...
    'allowed_gap_sec', options.allowed_gap_sec, ...
    'high_threshold', options.high_threshold, ...
    'score_quantile_probability', options.score_quantile, ...
    'eligible_lead_count', lead_count, ...
    'per_lead_decision_score', per_lead_score, ...
    'per_lead_high_duration_fraction', high_fraction, ...
    'per_lead_longest_high_run_sec', longest_high_run, ...
    'per_lead_score_quantile', score_quantile, ...
    'cross_lead_concurrent_fraction', concurrent_fraction, ...
    'cross_lead_agreement_duration_sec', agreement_duration, ...
    'decision_window_record_score', aggregate.score, ...
    'record_aggregation', aggregate, ...
    'beat_start_sec', beat_start_sec, ...
    'beat_end_sec', beat_end_sec, ...
    'overlap_duration_sec', overlap_duration, ...
    'high_mask', high_mask);
end

function options = normalize_options(options, anomaly_result)
required = {'fs'};
if ~all(isfield(options, required)) || ~(isnumeric(options.fs) && ...
        isscalar(options.fs) && isfinite(options.fs) && options.fs > 0)
    error('calculate_temporal_evidence:BadFs', 'options.fs must be a positive scalar.');
end
default_end = max(double(anomaly_result.beat_end_idx(:))) / double(options.fs);
options = default_field(options, 'window_start_sec', 0);
options = default_field(options, 'window_end_sec', default_end);
options = default_field(options, 'allowed_gap_sec', 0);
options = default_field(options, 'high_threshold', anomaly_result.beat_threshold);
options = default_field(options, 'score_quantile', 0.95);
options = default_field(options, 'min_agreeing_leads', min(2, ...
    max(1, size(anomaly_result.per_lead_beat_anomaly, 2))));
options = default_field(options, 'record_aggregation', 'maximum');
options = default_field(options, 'record_quorum', 1);
values = [options.window_start_sec, options.window_end_sec, ...
    options.allowed_gap_sec, options.high_threshold, options.score_quantile];
if any(~isfinite(values)) || options.window_start_sec < 0 || ...
        options.window_end_sec <= options.window_start_sec || ...
        options.allowed_gap_sec < 0 || options.high_threshold < 0 || ...
        options.high_threshold > 1 || options.score_quantile < 0 || ...
        options.score_quantile > 1
    error('calculate_temporal_evidence:InvalidOptions', ...
        'Temporal window, gap, threshold, and quantile options are invalid.');
end
if ~(isnumeric(options.min_agreeing_leads) && ...
        isscalar(options.min_agreeing_leads) && ...
        isfinite(options.min_agreeing_leads) && ...
        options.min_agreeing_leads >= 1 && ...
        options.min_agreeing_leads == fix(options.min_agreeing_leads)) || ...
        options.min_agreeing_leads > size(anomaly_result.per_lead_beat_anomaly, 2)
    error('calculate_temporal_evidence:InvalidQuorum', ...
        'min_agreeing_leads must be a positive integer not exceeding the eligible lead count.');
end
end

function value = default_field(value, name, default_value)
if ~isfield(value, name)
    value.(name) = default_value;
end
end

function duration = longest_run(starts, ends, selected, allowed_gap)
duration = 0;
run_start = NaN;
run_end = NaN;
for idx = 1:numel(starts)
    if ~selected(idx)
        if isfinite(run_start), duration = max(duration, run_end - run_start); end
        run_start = NaN; run_end = NaN;
        continue;
    end
    if ~isfinite(run_start)
        run_start = starts(idx); run_end = ends(idx);
    elseif starts(idx) <= run_end + allowed_gap
        run_end = max(run_end, ends(idx));
    else
        duration = max(duration, run_end - run_start);
        run_start = starts(idx); run_end = ends(idx);
    end
end
if isfinite(run_start), duration = max(duration, run_end - run_start); end
end

function value = weighted_quantile(scores, weights, probability)
[scores, order] = sort(scores(:));
weights = weights(order);
cumulative = cumsum(weights) / sum(weights);
value = scores(find(cumulative >= probability, 1, 'first'));
end
