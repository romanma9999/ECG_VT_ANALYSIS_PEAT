function runtime_input = prepare_htm_input_from_workspace( ...
        channel_name, signal_vec, Fs, training_endpoint_raw, htm_cfg, beat_start_raw, beat_end_raw)
% PREPARE_HTM_INPUT_FROM_WORKSPACE - Build HTM runtime input payload.
% Reference: ./specs/core/input_spec.md
% MATLAB R2024b baseline.

if nargin < 5
    error('prepare_htm_input_from_workspace:InvalidInput', ...
        'training_endpoint_raw and htm_cfg are required.');
end
if nargin < 6
    beat_start_raw = [];
    beat_end_raw = [];
end

signal_vec = double(signal_vec(:));
Fs = double(Fs);
channel_name = upper(char(string(channel_name)));
if ~(isscalar(training_endpoint_raw) && isnumeric(training_endpoint_raw) && isfinite(training_endpoint_raw))
    error('prepare_htm_input_from_workspace:BadTrainingEndpoint', ...
        'training_endpoint_raw must be a finite numeric scalar.');
end
training_endpoint_raw = min(max(0, floor(double(training_endpoint_raw))), numel(signal_vec));
runtime_input = build_htm_runtime_input( ...
    signal_vec, Fs, channel_name, training_endpoint_raw, htm_cfg, beat_start_raw, beat_end_raw);
end
