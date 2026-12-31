function enc_cfg = htm_resolve_encoder_cfg(input_data, htm_cfg, stage1_data)
% HTM_RESOLVE_ENCODER_CFG - Resolve encoder range and sparsity settings.

if htm_cfg.custom_minmax_enabled
    minimum = double(htm_cfg.custom_min);
    maximum = double(htm_cfg.custom_max);
elseif double(htm_cfg.channel_type) == 0
    if strcmpi(htm_cfg.value_type, 'diff')
        addon = 0.05 * (stage1_data.diff.max - stage1_data.diff.min);
        minimum = stage1_data.diff.min - addon;
        maximum = stage1_data.diff.max + addon;
    else
        addon = 0.05 * (stage1_data.value.max - stage1_data.value.min);
        minimum = stage1_data.value.min - addon;
        maximum = stage1_data.value.max + addon;
    end
else
    minimum = input_data.feature_min;
    maximum = input_data.feature_max;
end

if ~(isfinite(minimum) && isfinite(maximum))
    error('htm_ecg_record_process:HTMExecutionFailed', ...
        'Resolved encoder min/max must be finite.');
end
if htm_cfg.custom_minmax_enabled && maximum <= minimum
    error('htm_resolve_encoder_cfg:BadCustomMinMax', ...
        'Resolved custom encoder maximum must be greater than its minimum.');
elseif maximum <= minimum
    maximum = minimum + 1;
end

if double(htm_cfg.channel_type) == 0
    active_bits = max(1, floor(double(htm_cfg.sdr_size) * double(htm_cfg.sdr_sparsity)));
    bridge_cfg = struct( ...
        'minimum', minimum, ...
        'maximum', maximum, ...
        'category', false, ...
        'size', double(htm_cfg.sdr_size), ...
        'sparsity', double(htm_cfg.sdr_sparsity));
else
    active_bits = max(1, floor(double(htm_cfg.sdr_size) / max(1, maximum - minimum + 1)));
    bridge_cfg = struct( ...
        'minimum', minimum, ...
        'maximum', maximum, ...
        'category', true, ...
        'active_bits', active_bits);
end

enc_cfg = struct( ...
    'minimum', minimum, ...
    'maximum', maximum, ...
    'active_bits', active_bits, ...
    'bridge_cfg', bridge_cfg);
end
