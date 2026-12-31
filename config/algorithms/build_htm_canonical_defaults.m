function cfg = build_htm_canonical_defaults()
% BUILD_HTM_CANONICAL_DEFAULTS Build the canonical nested HTM contract.
% Reference: ./specs/core/parameter_validation_rules.md
% Canonical nested defaults are owned here; runtime flattening belongs only to
% the private strategy adapters under ecg_algorithms/htm/variants/.

project_root = fileparts(fileparts(fileparts(mfilename('fullpath'))));

% Options: sample_stream, beat_segment. Selects the HTM execution variant.
cfg.variant = 'sample_stream';

% Options: matlab. Selects the supported HTM execution backend.
cfg.backend.kind = 'matlab';
% Path used for generated HTM MEX binaries.
cfg.backend.matlab.output_dir = fullfile(project_root, 'ecg_algorithms', 'htm', 'native', 'mex');
% Names the HTM MEX entry point loaded by the native bridge.
cfg.backend.matlab.runner = 'htm_ecgad_thin_bridge_mex_v2';
% Names the compiler family required for a compatible native MEX build.
cfg.backend.matlab.compiler_shortname = resolve_compiler();
% Path containing the htm.core public headers used for native builds.
cfg.backend.native.include_dir = resolve_include_dir(project_root);
% Path to the platform-specific htm.core library used for native builds.
cfg.backend.native.library_path = resolve_library_path(project_root);
% Range: [0,4294967295]. Seeds deterministic HTM permutations.
cfg.backend.permutation_seed = 12345;

% Range: > 0. Sets the record-to-HTM sampling stride.
cfg.preprocessing.sampling = 1;

% Controls shared preprocessing-based learning eligibility.
cfg.learning.gate = htm_config('learning_gate_defaults');

% Options: true, false. Enables concise HTM runtime diagnostics.
cfg.output.verbose = true;
% Options: true, false. Includes canonical per-lead data in record output.
cfg.output.return_lead_data_array = false;
% Range: > 0. Limits captured native-runner output excerpts in characters.
cfg.output.exec_output_excerpt_chars = 800;

% Options: true, false. Enables optional event-level diagnostics.
cfg.event_evaluation.enabled = true;
% Range: >= 0. Extends event matching by this many beats.
cfg.event_evaluation.grace_beats = 5;
% Range: >= 0 seconds. Extends event matching by this duration.
cfg.event_evaluation.grace_seconds = 0;
% Options: true, false. Unifies policy outputs for event diagnostics.
cfg.event_evaluation.unify_policies = false;

% Options: 0, 1. Selects the configured ECG channel representation.
cfg.sample_stream.encoder.channel_type = 0;
% Range: > 0. Sets the sparse distributed representation width.
cfg.sample_stream.encoder.sdr_size = 512;
% Range: (0,1). Sets the active fraction of the sparse representation.
cfg.sample_stream.encoder.sdr_sparsity = 0.02;
% Range: > 0. Sets the encoder neighborhood window.
cfg.sample_stream.encoder.window = 1;
% Options: true, false. Selects tight encoder-window placement.
cfg.sample_stream.encoder.window_tight = true;
% Options: raw, diff. Selects the value series presented to the encoder.
cfg.sample_stream.encoder.value_type = 'raw';
% Options: raw, diff. Selects the encoder input representation.
cfg.sample_stream.encoder.encoding_type = 'raw';
% Options: true, false. Enables caller-supplied encoder limits.
cfg.sample_stream.encoder.custom_range.enabled = false;
% Lower encoder limit used when custom limits are enabled.
cfg.sample_stream.encoder.custom_range.min = 2;
% Upper encoder limit used when custom limits are enabled.
cfg.sample_stream.encoder.custom_range.max = 3;
% Options: true, false. Enables CPSE encoder permutation.
cfg.sample_stream.encoder.cpse.enabled = false;
% Range: > 0. Sets the CPSE permutation length.
cfg.sample_stream.encoder.cpse.length = 1;

% Options: off, during_training, end_training. Controls TM permanence timing.
cfg.sample_stream.learning.freeze_type = 'off';
% Options: always, train_only. Controls when Temporal Memory may learn.
cfg.sample_stream.learning.learn_type = 'always';
% Range: >= 0. Sets the allowed gap between connected segments.
cfg.sample_stream.learning.connection_segments_gap = 1;

% Options: true, false. Enables the optional parameter-search stage.
cfg.sample_stream.search.enabled = false;
% Range: > 0. Sets the moving anomaly-sum window in samples.
cfg.sample_stream.search.sum_window = 120;
% Range: [0,1]. Sets the summed-anomaly decision threshold.
cfg.sample_stream.search.sum_threshold = 0.6;

% Options: true, false. Enables encoding-duration profiling.
cfg.sample_stream.delay.enabled = false;
% Range: >= 0. Sets the profiled encoding-duration value.
cfg.sample_stream.delay.duration_value = 0;
% Range: > 0. Sets the number of encoding-duration histogram bins.
cfg.sample_stream.delay.bins = 10;

% Range: >= 0. Sets the replay buffer capacity in samples.
cfg.sample_stream.replay.buffer_size = 0;
% Range: > 0. Sets the maximum native TM batch size.
cfg.sample_stream.backend.tm_batch_flush_size = 4096;
% Options: raw_anomaly, anomaly_likelihood. Selects the retained HTM score source.
cfg.sample_stream.scoring.source = 'raw_anomaly';
% Options: max, mean, p95. Reduces sample anomaly scores to beat scores.
cfg.sample_stream.aggregation = 'max';
% Range: > 0. Sets the resampled points stored for each output beat.
cfg.sample_stream.output.resample_points = 128;

% Range: [0,1]. Sets the beat-segment prediction threshold.
cfg.beat_segment.prediction.threshold = 0.5;
% Options: threshold, top20. Selects the beat-segment prediction rule.
cfg.beat_segment.prediction.mode = 'threshold';
% Options: max, mean, p95. Aggregates segment scores within each beat.
cfg.beat_segment.aggregation = 'max';
% Options: BEAT_LEVEL, LEAD_LEVEL. Selects normalization scope.
cfg.beat_segment.normalization.scope = 'LEAD_LEVEL';
% Range: >= 0 beats. Excludes initial beats from normalization decisions.
cfg.beat_segment.normalization.warmup_beats = 0;
end

function include_dir = resolve_include_dir(project_root)
include_dir = fullfile(project_root, 'external', 'htm.core', 'build', 'release', 'include');
if ~isfolder(include_dir)
    include_dir = fullfile(project_root, 'external', 'htm.core', 'src');
end
end

function library_path = resolve_library_path(project_root)
release_root = fullfile(project_root, 'external', 'htm.core', 'build', 'release', 'lib');
library_path = fullfile(release_root, 'htm_core.lib');
end

function compiler = resolve_compiler()
if ispc
    compiler = 'MSVCPP160';
else
    compiler = 'g++';
end
end
