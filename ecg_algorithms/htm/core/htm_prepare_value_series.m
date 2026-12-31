function v1_values = htm_prepare_value_series(signal_vec, htm_cfg, enc_cfg)
% HTM_PREPARE_VALUE_SERIES - Prepare windowed/raw-or-diff values for encoding.

values = double(signal_vec(:));
if isempty(values)
    v1_values = zeros(0, 1);
    return;
end

if strcmpi(htm_cfg.value_type, 'raw')
    values = clamp_values(values, enc_cfg.minimum, enc_cfg.maximum);
end

window = max(1, round(double(htm_cfg.window)));
if window <= 1
    windowed = values;
else
    windowed = movmean(values, [window - 1, 0], 'Endpoints', 'shrink');
end

if strcmpi(htm_cfg.value_type, 'diff')
    v1_values = [nan; diff(windowed)];
    valid_mask = ~isnan(v1_values);
    v1_values(valid_mask) = clamp_values(v1_values(valid_mask), enc_cfg.minimum, enc_cfg.maximum);
else
    v1_values = windowed;
end
end

function values = clamp_values(values, min_val, max_val)
% CLAMP_VALUES - Support clamp values within the ECG algorithm implementation.
values = double(values);
too_low = values < min_val;
too_high = values > max_val;
values(too_low) = min_val + 1e-6;
values(too_high) = max_val - 1e-6;
end
