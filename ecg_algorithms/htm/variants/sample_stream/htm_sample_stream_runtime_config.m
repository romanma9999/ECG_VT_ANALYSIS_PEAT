function legacy = htm_sample_stream_runtime_config(cfg)
% HTM_SAMPLE_STREAM_RUNTIME_CONFIG Adapt validated nested config for existing core helpers.

legacy = struct();
legacy.backend = cfg.backend.kind;
legacy.matlab_mex_output_dir = cfg.backend.matlab.output_dir;
legacy.matlab_mex_runner = cfg.backend.matlab.runner;
legacy.matlab_required_compiler_shortname = cfg.backend.matlab.compiler_shortname;
legacy.htm_core_include_dir = cfg.backend.native.include_dir;
legacy.htm_core_lib_path = cfg.backend.native.library_path;
legacy.permutation_seed = cfg.backend.permutation_seed;
legacy.sampling = cfg.preprocessing.sampling;
legacy.learning_gate = cfg.learning.gate;
legacy.verbose = cfg.output.verbose;
legacy.return_lead_data_array = cfg.output.return_lead_data_array;
legacy.exec_output_excerpt_chars = cfg.output.exec_output_excerpt_chars;
legacy.event_eval_enabled = cfg.event_evaluation.enabled;
legacy.event_grace_beats = cfg.event_evaluation.grace_beats;
legacy.event_grace_seconds = cfg.event_evaluation.grace_seconds;
legacy.event_unify_policies = cfg.event_evaluation.unify_policies;

sample = cfg.sample_stream;
legacy.channel_type = sample.encoder.channel_type;
legacy.sdr_size = sample.encoder.sdr_size;
legacy.sdr_sparsity = sample.encoder.sdr_sparsity;
legacy.window = sample.encoder.window;
legacy.window_tight = sample.encoder.window_tight;
legacy.value_type = sample.encoder.value_type;
legacy.encoding_type = sample.encoder.encoding_type;
legacy.custom_minmax_enabled = sample.encoder.custom_range.enabled;
legacy.custom_min = sample.encoder.custom_range.min;
legacy.custom_max = sample.encoder.custom_range.max;
legacy.cpse_encoder_enabled = sample.encoder.cpse.enabled;
legacy.cpse_len = sample.encoder.cpse.length;
legacy.freeze_type = sample.learning.freeze_type;
legacy.learn_type = sample.learning.learn_type;
legacy.connection_segments_gap = sample.learning.connection_segments_gap;
legacy.search_best_parameters = sample.search.enabled;
legacy.sum_window = sample.search.sum_window;
legacy.sum_threshold = sample.search.sum_threshold;
legacy.encoding_duration_enabled = sample.delay.enabled;
legacy.encoding_duration_value = sample.delay.duration_value;
legacy.encoding_duration_bins = sample.delay.bins;
legacy.replay_buffer = sample.replay.buffer_size;
legacy.tm_batch_flush_size = sample.backend.tm_batch_flush_size;
legacy.sample_to_beat_aggregation = sample.aggregation;
legacy.lead_data_resample_points = sample.output.resample_points;
end
