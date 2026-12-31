function resolved = htm_resolve_variant(cfg)
% HTM_RESOLVE_VARIANT Resolve runtime-only strategy metadata from validated config.

resolved.variant = cfg.variant;
resolved.config = cfg;
resolved.config_hash = htm_config_hash(cfg);
resolved.result_contract = @htm_result_contract;

switch cfg.variant
    case 'sample_stream'
        resolved.strategy = @htm_sample_stream_process_lead;
        resolved.strategy_name = 'htm_sample_stream_process_lead';
        resolved.profile = struct();
    case 'beat_segment'
        resolved.strategy = @htm_beat_segment_process_lead;
        resolved.strategy_name = 'htm_beat_segment_process_lead';
        resolved.profile = htm_beat_segment_profile();
    otherwise
        error('htm_resolve_variant:UnsupportedVariant', ...
            'Unsupported canonical HTM variant: %s.', cfg.variant);
end
end
