function result = calculate_sustained_multilead_consensus( ...
        raw_anomalous, min_per_lead, min_consensus_leads, min_consensus_beats)
% CALCULATE_SUSTAINED_MULTILEAD_CONSENSUS Apply exact two-stage persistence.
% Reference: ./specs/core/input_spec.md and ./specs/core/error_handling_rules.md.

if ~islogical(raw_anomalous) || ~ismatrix(raw_anomalous) || ...
        size(raw_anomalous, 2) < 1
    error('calculate_sustained_multilead_consensus:InvalidMask', ...
        'raw_anomalous must be a B-by-L logical matrix with at least one lead.');
end
validate_positive_integer(min_per_lead, 'min_per_lead');
validate_positive_integer(min_consensus_leads, 'min_consensus_leads');
validate_positive_integer(min_consensus_beats, 'min_consensus_beats');

lead_count = size(raw_anomalous, 2);
if lead_count >= 2 && min_consensus_leads > lead_count
    error('calculate_sustained_multilead_consensus:ConsensusLeadCountExceeded', ...
        'min_consensus_leads must not exceed the eligible lead count.');
end
sustained = false(size(raw_anomalous));
for lead_idx = 1:lead_count
    sustained(:, lead_idx) = retain_minimum_true_runs( ...
        raw_anomalous(:, lead_idx), min_per_lead);
end
support = sum(sustained, 2);
if lead_count == 1
    consensus_candidate = sustained(:, 1);
    confirmed = sustained(:, 1);
else
    consensus_candidate = support >= min_consensus_leads;
    confirmed = retain_minimum_true_runs( ...
        consensus_candidate, min_consensus_beats);
end
result = struct( ...
    'raw_anomalous_mask_by_lead', raw_anomalous, ...
    'sustained_candidate_mask_by_lead', sustained, ...
    'lead_support_count', double(support), ...
    'consensus_candidate_mask', logical(consensus_candidate), ...
    'confirmed_anomalous_beat_mask', logical(confirmed), ...
    'min_consecutive_anomalous_beats_per_lead', double(min_per_lead), ...
    'min_consensus_leads', double(min_consensus_leads), ...
    'min_consecutive_consensus_beats', double(min_consensus_beats), ...
    'eligible_lead_count', double(lead_count));
end

function retained = retain_minimum_true_runs(values, minimum_length)
values = logical(values(:));
retained = false(size(values));
edges = diff([false; values; false]);
starts = find(edges == 1);
ends = find(edges == -1) - 1;
keep = (ends - starts + 1) >= minimum_length;
for idx = find(keep).'
    retained(starts(idx):ends(idx)) = true;
end
end

function validate_positive_integer(value, name)
if ~(isnumeric(value) && isscalar(value) && isfinite(value) && ...
        value >= 1 && value == fix(value))
    error('calculate_sustained_multilead_consensus:InvalidParameter', ...
        '%s must be a positive integer.', name);
end
end
