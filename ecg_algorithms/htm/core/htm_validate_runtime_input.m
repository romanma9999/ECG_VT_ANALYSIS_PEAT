function htm_validate_runtime_input(input_data)
% HTM_VALIDATE_RUNTIME_INPUT - Validate the MATLAB-to-native HTM runtime payload.
% Reference: ./specs/core/input_spec.md
% MATLAB R2024b baseline.

if ~isstruct(input_data)
    error('htm_ecg_record_process:HTMInvalidRuntimeInput', ...
        'HTM runtime input must be a struct.');
end

required_fields = { ...
    'raw_signal', 'filtered_signal', 'attack_label_full', 'training_count', ...
    'fs', 'feature_name', 'feature_min', 'feature_max', 'sampling'};

for i = 1:numel(required_fields)
    field_name = required_fields{i};
    if ~isfield(input_data, field_name) || isempty(input_data.(field_name))
        error('htm_ecg_record_process:HTMInvalidRuntimeInput', ...
            'HTM runtime input field ''%s'' is required.', field_name);
    end
end

raw_signal = double(input_data.raw_signal(:));
filtered_signal = double(input_data.filtered_signal(:));
attack_label_full = double(input_data.attack_label_full(:));
signal_len = numel(filtered_signal);

if isempty(raw_signal) || isempty(filtered_signal)
    error('htm_ecg_record_process:HTMInvalidRuntimeInput', ...
        'HTM runtime input signals must be non-empty vectors.');
end
if numel(raw_signal) ~= signal_len
    error('htm_ecg_record_process:HTMInvalidRuntimeInput', ...
        'raw_signal and filtered_signal must have the same length.');
end
if numel(attack_label_full) ~= numel(raw_signal)
    error('htm_ecg_record_process:HTMInvalidRuntimeInput', ...
        'attack_label_full must match raw_signal length.');
end
if any(~isfinite(raw_signal)) || any(~isfinite(filtered_signal))
    error('htm_ecg_record_process:HTMInvalidRuntimeInput', ...
        'HTM runtime input signals must contain only finite values.');
end
if ~isscalar(input_data.fs) || ~isnumeric(input_data.fs) || ~isfinite(input_data.fs) || input_data.fs <= 0
    error('htm_ecg_record_process:HTMInvalidRuntimeInput', ...
        'HTM runtime input fs must be a positive scalar.');
end
if ~isscalar(input_data.training_count) || ~isnumeric(input_data.training_count) || ...
        ~isfinite(input_data.training_count) || input_data.training_count < 0 || ...
        floor(input_data.training_count) ~= input_data.training_count || ...
        input_data.training_count > signal_len
    error('htm_ecg_record_process:HTMInvalidRuntimeInput', ...
        'HTM runtime input training_count must be an integer in [0..numel(filtered_signal)].');
end
if ~isscalar(input_data.sampling) || ~isnumeric(input_data.sampling) || ...
        ~isfinite(input_data.sampling) || input_data.sampling < 1 || ...
        floor(input_data.sampling) ~= input_data.sampling
    error('htm_ecg_record_process:HTMInvalidRuntimeInput', ...
        'HTM runtime input sampling must be a positive integer.');
end
if ~(ischar(input_data.feature_name) || isstring(input_data.feature_name)) || ...
        strlength(string(input_data.feature_name)) == 0
    error('htm_ecg_record_process:HTMInvalidRuntimeInput', ...
        'HTM runtime input feature_name must be a non-empty string.');
end
if ~isscalar(input_data.feature_min) || ~isscalar(input_data.feature_max) || ...
        ~isnumeric(input_data.feature_min) || ~isnumeric(input_data.feature_max) || ...
        ~isfinite(input_data.feature_min) || ~isfinite(input_data.feature_max) || ...
        input_data.feature_max <= input_data.feature_min
    error('htm_ecg_record_process:HTMInvalidRuntimeInput', ...
        'HTM runtime input feature_min and feature_max must be finite scalars with feature_max > feature_min.');
end

if isfield(input_data, 'learn_mask') && ~isempty(input_data.learn_mask)
    learn_mask = input_data.learn_mask(:);
    if numel(learn_mask) ~= signal_len || ...
            ~(islogical(learn_mask) || isnumeric(learn_mask))
        error('htm_ecg_record_process:HTMInvalidRuntimeInput', ...
            'HTM runtime input learn_mask must be logical/numeric and match filtered_signal length.');
    end
end

if isfield(input_data, 'beat_start_idx') || isfield(input_data, 'beat_end_idx')
    if ~isfield(input_data, 'beat_start_idx') || ~isfield(input_data, 'beat_end_idx')
        error('htm_ecg_record_process:HTMInvalidRuntimeInput', ...
            'HTM runtime input beat_start_idx and beat_end_idx must be provided together.');
    end
    beat_start_idx = double(input_data.beat_start_idx(:));
    beat_end_idx = double(input_data.beat_end_idx(:));
    if numel(beat_start_idx) ~= numel(beat_end_idx) || ...
            any(~isfinite(beat_start_idx)) || any(~isfinite(beat_end_idx)) || ...
            any(beat_start_idx < 1 | beat_end_idx < beat_start_idx | beat_end_idx > signal_len)
        error('htm_ecg_record_process:HTMInvalidRuntimeInput', ...
            'HTM runtime beat indices must be finite, matched, and within filtered_signal bounds.');
    end
end
end
