function record_output = htm_ecg_record_process(record_input)
% HTM_ECG_RECORD_PROCESS - Root HTM record processor for run_peat.
%
% Root status:
%   This is the dispatch root selected when cfg.processing_mode is 'htm'.
%   It owns record-level HTM orchestration and delegates lead-specific
%   scoring to ecg_algorithms/htm/core helpers.
%
% Input contract:
%   record_input is the pipeline record struct produced upstream by
%   build_record_process_input. Required fields are signal, Fs, siginfo,
%   policy_cfg, and record_runtime. The first policy row supplies only
%   primitive threshold metadata; no reducer or anomaly policy is executed.
%   must validate against ./specs/core/input_spec.md before plot/analysis use.
%
% Output contract:
%   record_output has beat_start, beat_end, normalized_detector_result, and
%   optional lead_data_array/diagnostic fields for materialization.
%
% Pipeline stages:
%   1. Prepare the shared quantized ECG reference grid.
%   2. Resolve policy/runtime configuration and the native HTM session.
%   3. Process all valid leads through htm_run_record_leads.
%   4. Emit one normalized detector result for offline materialization.
%
% Main callees:
%   normalize_policy_config, htm_resolve_record_strategy,
%   htm_resolve_native_session, prepare_ecg_reference_grid,
%   htm_run_record_leads, build_htm_normalized_detector_result.
%
% Data flow and assumptions:
%   Processing is relative to filtered_signal once lead_data is assembled,
%   while this root first quantizes the raw record matrix using siginfo.Gain.
%   Beat boundaries are computed once from the selected reference lead and
%   then reused for every processed lead. External WFDB/dataset adaptors and
%   native HTM bridge code are treated as black boxes.
%
% Invariants and side effects:
%   Function signatures and record_output field names are pipeline contracts.
%   htm_resolve_native_session may initialize bridge/native state. Empty beat
%   grids fail with htm_ecg_record_process:NoBeats before native state is
%   initialized. Behavior inferred from call sites: record_input validation
%   is performed by upstream pipeline guards, not repeated here.
% MATLAB R2024b baseline.

record_started = tic;

% Stage 1: Unpack normalized record components and prepare the reference grid.
signal = record_input.signal;
Fs = record_input.Fs;
siginfo = record_input.siginfo;
reference = prepare_ecg_reference_grid(signal, Fs, siginfo);
Fs = reference.fs;

% A prepared but empty grid remains an HTM-specific post-grid failure.
if isempty(reference.beat_start)
    error('htm_ecg_record_process:NoBeats', ...
        'HTM did not produce beat boundaries for detector materialization.');
end
% Stage 2: Normalize policy/runtime configuration and initialize HTM state.
policy_cfg = record_input.policy_cfg;
record_runtime = record_input.record_runtime;
primitive_cfg = normalize_policy_config(policy_cfg);
primitive_cfg = primitive_cfg(1);
resolved_variant = htm_resolve_record_strategy(record_runtime);
htm_cfg = resolved_variant.runtime_config;
score_source_selection = resolve_htm_score_source_selection( ...
    record_runtime, resolved_variant);
training_beats = resolve_htm_training_beats(record_runtime);
htm_resolve_native_session(htm_cfg);

% Stage 3: Run HTM per lead and retain detector primitives only.
lead_result = htm_run_record_leads( ...
    reference.raw_signal, reference.valid_lead_idxs, reference.all_lead_names, ...
    Fs, reference.beat_start, reference.beat_end, ...
    training_beats, primitive_cfg, resolved_variant, score_source_selection);
normalized_detector_result = build_htm_normalized_detector_result( ...
    record_input, resolved_variant, Fs, reference.beat_start, reference.beat_end, ...
    lead_result, toc(record_started));

record_output = struct( ...
    'beat_start', reference.beat_start, ...
    'beat_end', reference.beat_end, ...
    'lead_data_array', lead_result.lead_data_array, ...
    'htm_diagnostics', htm_build_diagnostics_envelope( ...
        resolved_variant, lead_result.lead_names, lead_result.diagnostics), ...
    'normalized_detector_result', normalized_detector_result);
end

function selection = resolve_htm_score_source_selection(~, resolved_variant)
if strcmp(resolved_variant.variant, 'beat_segment')
    source_ids = {'raw_anomaly'};
    primary_source_id = 'raw_anomaly';
else
    configured_source = char(string( ...
        resolved_variant.config.sample_stream.scoring.source));
    source_ids = {configured_source};
    primary_source_id = configured_source;
    if ~any(strcmp(source_ids, primary_source_id))
        primary_source_id = source_ids{1};
    end
end

supported = {'raw_anomaly', 'anomaly_likelihood'};
if isempty(source_ids) || any(~ismember(source_ids, supported)) || ...
        (strcmp(resolved_variant.variant, 'beat_segment') && ...
        any(~strcmp(source_ids, 'raw_anomaly')))
    error('htm_ecg_record_process:UnsupportedScoreSource', ...
        'The selected HTM variant does not support the requested score source set.');
end
selection = struct( ...
    'source_ids', {source_ids}, ...
    'primary_source_id', primary_source_id);
end

function training_beats = resolve_htm_training_beats(record_runtime)
% RESOLVE_HTM_TRAINING_BEATS - Read cfg.training_beats from record runtime context.
if isstruct(record_runtime) && isfield(record_runtime, 'training_beats')
    training_beats = record_runtime.training_beats;
else
    training_beats = 0;
end

if ~(isscalar(training_beats) && isnumeric(training_beats) && isfinite(training_beats) && ...
        training_beats >= 0 && floor(training_beats) == training_beats)
    error('htm_ecg_record_process:BadTrainingBeats', ...
        'cfg.training_beats must be a non-negative integer.');
end
end
