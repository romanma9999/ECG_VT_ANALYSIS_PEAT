function legacy = htm_beat_segment_runtime_config(cfg)
% HTM_BEAT_SEGMENT_RUNTIME_CONFIG Adapt validated canonical beat-segment config.
% Reference: ./specs/core/parameter_validation_rules.md

legacy = htm_sample_stream_runtime_config(cfg);
profile = htm_beat_segment_profile();

legacy.sdr_size = profile.sdr_width;
legacy.sdr_sparsity = profile.active_bits / profile.sdr_width;
legacy.channel_type = 0;
legacy.search_best_parameters = false;
legacy.cpse_encoder_enabled = false;
legacy.encoding_duration_enabled = false;
legacy.encoding_type = 'raw';
legacy.value_type = 'raw';
legacy.learn_type = 'always';
legacy.lead_data_resample_points = profile.samples_per_beat;

beat = cfg.beat_segment;
legacy.beat_segment = struct( ...
    'prediction_threshold', beat.prediction.threshold, ...
    'prediction_mode', char(string(beat.prediction.mode)), ...
    'beat_aggregation', char(string(beat.aggregation)), ...
    'lead_normalization_scope', char(string(beat.normalization.scope)), ...
    'warmup_beats', double(beat.normalization.warmup_beats));
end
