function stage3_result = htm_stage3_profile(input_data, htm_cfg, stage1_data, runtime_ctx)
% HTM_STAGE3_PROFILE - Stage 3 encoding-duration profile in MATLAB.

if nargin < 4 || isempty(runtime_ctx)
    runtime_ctx = struct();
end
native_session = htm_get_runtime_native_session(runtime_ctx, htm_cfg);

delay_bins = htm_delay_bins_default();
delay_hist = zeros(numel(delay_bins) + 1, 1);
delay_hist_count = 0;
prev_delay_bin_idx = 0;
current_encoding_duration = 0;

enc_cfg = htm_resolve_encoder_cfg(input_data, htm_cfg, stage1_data);
enc_info = htm_native_call(native_session, 'encoder_create', enc_cfg.bridge_cfg);
enc_handle = enc_info.handle;
cleanup_obj = onCleanup(@() htm_native_call(native_session, 'encoder_destroy', enc_handle)); %#ok<NASGU>

max_records_to_run = min(input_data.training_count, numel(input_data.filtered_signal));
v1_values = htm_prepare_value_series(input_data.filtered_signal(1:max_records_to_run), htm_cfg, enc_cfg);
valid_mask = ~isnan(v1_values);
valid_indices = find(valid_mask);
if ~isempty(valid_indices)
    encoded_sparse_idx = htm_encode_many_to_index_cells( ...
        native_session, enc_handle, v1_values(valid_indices));
else
    encoded_sparse_idx = cell(1, 0);
end

max_encoding_duration = 0;
prev_default_encoding_delay = [];
n_valid = numel(valid_indices);
for p = 1:n_valid
    idx = valid_indices(p);
    default_encoding = encoded_sparse_idx{p};

    delay_bin_idx = htm_get_delay_bin_idx(delay_bins, current_encoding_duration);
    if delay_bin_idx ~= prev_delay_bin_idx
        prev_delay_bin_idx = delay_bin_idx;
    end

    completed_duration = current_encoding_duration;
    [prev_default_encoding_delay, current_encoding_duration, reset_delay] = ...
        htm_update_delay_duration( ...
        idx, default_encoding, prev_default_encoding_delay, current_encoding_duration, enc_cfg.active_bits);
    if reset_delay
        delay_hist(delay_bin_idx + 1) = delay_hist(delay_bin_idx + 1) + 1;
        delay_hist_count = delay_hist_count + 1;
        max_encoding_duration = max(max_encoding_duration, completed_duration);
    end
end
max_encoding_duration = max(max_encoding_duration, current_encoding_duration);

if delay_hist_count > 0
    delay_hist_percent = delay_hist * 100.0 / delay_hist_count;
else
    delay_hist_percent = zeros(size(delay_hist));
end

stage3_result = struct( ...
    'max_encoding_duration', max_encoding_duration, ...
    'delay_hist', delay_hist_percent(:).');
end
