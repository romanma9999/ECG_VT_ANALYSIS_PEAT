function lead_result = htm_run_record_leads( ...
        raw_signal, valid_lead_idxs, all_lead_names, Fs, beat_start_local, beat_end_local, ...
        training_beats, policy_cfgs, resolved_variant, score_source_selection)
% HTM_RUN_RECORD_LEADS - Execute the common HTM lead loop for one strategy.
%
% Algorithm ownership:
%   HTM record/lead coordinator. This helper is below htm_ecg_record_process
%   and above the selected variant strategy.
%
% Role in flow:
%   Iterates selected valid leads, prepares HTM runtime input, executes the
%   selected strategy, validates its common result contract, and packages
%   results for htm_aggregate_policy_results.
%
% Inputs and outputs:
%   raw_signal is the quantized record matrix. beat_start_local/beat_end_local
%   are shared reference boundaries. lead_result contains types, beat_scores,
%   sample_scores, thresholds, and optional lead_data_array.
%
% Invariants and side effects:
%   Variant calls may reset/use native session state. Optional
%   lead_data is validated during build_optional_lead_data. Reference:
%   ./specs/core/input_spec.md.
% MATLAB R2024b baseline.

htm_cfg = resolved_variant.runtime_config;

% Stage 1: Map record-domain beat boundaries into the shared sampled domain.
num_valid_leads = numel(valid_lead_idxs);
sample_step = max(1, round(double(htm_cfg.sampling)));
sample_count = numel(1:sample_step:size(raw_signal, 1));
training_endpoint_raw = derive_htm_training_endpoint(beat_end_local, training_beats);
[map_start, map_end] = map_boundaries_to_htm_domain( ...
    beat_start_local, beat_end_local, sample_count, htm_cfg.sampling);
threshold_cache = containers.Map('KeyType', 'char', 'ValueType', 'double');

% Stage 2: Initialize aligned lead result containers.
lead_types = strings(1, num_valid_leads);
lead_names = strings(1, num_valid_leads);
lead_beat_scores = cell(1, num_valid_leads);
lead_sample_scores = cell(1, num_valid_leads);
lead_diagnostics = cell(1, num_valid_leads);
branch_results = cell(1, num_valid_leads);
lead_thresholds = zeros(1, num_valid_leads);
if htm_cfg.return_lead_data_array
    lead_data_cells = cell(1, num_valid_leads);
else
    lead_data_cells = cell(1, 0);
end
% Stage 3: Process each selected lead and collect score arrays.
for k = 1:num_valid_leads
    lead_idx = valid_lead_idxs(k);
    lead_name = all_lead_names(lead_idx);
    lead_type = string(classify_lead_type(lead_name));
    [threshold, threshold_cache] = resolve_threshold_cached(threshold_cache, policy_cfgs(1), lead_type);
    strategy_context = struct( ...
        'lead_signal_raw', raw_signal(:, lead_idx), ...
        'lead_name', lead_name, ...
        'threshold', threshold, ...
        'Fs', Fs, ...
        'beat_start', beat_start_local, ...
        'beat_end', beat_end_local, ...
        'map_start', map_start, ...
        'map_end', map_end, ...
        'score_source_ids', {score_source_selection.source_ids}, ...
        'primary_score_source', score_source_selection.primary_source_id, ...
        'training_endpoint_raw', training_endpoint_raw, ...
        'policy_cfgs', policy_cfgs);
    [branch_result, lead_data] = resolved_variant.strategy( ...
        strategy_context, htm_cfg, resolved_variant);
    branch_result = resolved_variant.result_contract('validate', branch_result);

    lead_types(k) = lead_type;
    lead_names(k) = string(lead_name);
    lead_beat_scores{k} = branch_result.scores.beat;
    lead_sample_scores{k} = branch_result.scores.per_sample;
    lead_diagnostics{k} = branch_result.diagnostics;
    branch_results{k} = branch_result;
    lead_thresholds(k) = threshold;
    if htm_cfg.return_lead_data_array
        lead_data_cells{k} = lead_data;
    end
end

% Stage 4: Assemble the shared HTM lead-result contract.
lead_result = struct( ...
    'types', lead_types, ...
    'lead_names', lead_names, ...
    'beat_scores', {lead_beat_scores}, ...
    'sample_scores', {lead_sample_scores}, ...
    'thresholds', lead_thresholds, ...
    'diagnostics', combine_lead_diagnostics(lead_diagnostics), ...
    'branch_results', {branch_results}, ...
    'lead_data_array', combine_optional_lead_data(lead_data_cells));
end

function training_endpoint_raw = derive_htm_training_endpoint(beat_end_local, training_beats)
% DERIVE_HTM_TRAINING_ENDPOINT - Derive HTM fixed training endpoint from cfg.training_beats.
n_train = min(double(training_beats), numel(beat_end_local));
if n_train == 0
    training_endpoint_raw = 0;
else
    training_endpoint_raw = double(beat_end_local(n_train));
end
end

function [threshold, cache_map] = resolve_threshold_cached(cache_map, policy_cfg, lead_type)
% RESOLVE_THRESHOLD_CACHED - Resolve threshold cached for the active algorithm path.
key = char(lead_type);
if isKey(cache_map, key)
    threshold = cache_map(key);
    return;
end
scoring = resolve_lead_scoring(policy_cfg, lead_type);
threshold = double(scoring.beat_anomaly_threshold);
cache_map(key) = threshold;
end

function lead_data_array = combine_optional_lead_data(lead_data_cells)
% COMBINE_OPTIONAL_LEAD_DATA - Support combine optional lead data within the ECG algorithm implementation.
if isempty(lead_data_cells)
    lead_data_array = struct([]);
else
    lead_data_array = [lead_data_cells{:}];
end
end

function diagnostics = combine_lead_diagnostics(lead_diagnostics)
% COMBINE_LEAD_DIAGNOSTICS - Preserve lead-level HTM diagnostic sidecars.
if isempty(lead_diagnostics)
    diagnostics = struct([]);
else
    diagnostics = [lead_diagnostics{:}];
end
end
