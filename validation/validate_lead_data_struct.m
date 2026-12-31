function validate_lead_data_struct(lead_data)
%VALIDATE_LEAD_DATA_STRUCT Schema validation for ECG Analysis project.
% PLOT_RULES_REF: plotting_rules.md
% This centralizes strict checks previously duplicated across plotting functions.
% Reference: ./specs/core/input_spec.md (authoritative field definitions)
%
% Required fields (all mandatory):
%   raw_signal, filtered_signal, fs, beat_start_idx, beat_end_idx,
%   beats_resampled, per_beat_anom, per_sample_anom,
%   beat_anomaly_threshold, sample_anom_threshold,
%   beat_duration_sec, beat_noise_score, lead_name
%
% Errors reuse existing IDs/messages patterns defined in specs/core/error_handling_rules.md.

    if ~isstruct(lead_data)
        error('validate_lead_data_struct:NotStruct','lead_data must be a struct per project spec.');
    end

    must_have = {'raw_signal','filtered_signal','fs','beat_start_idx','beat_end_idx', ...
                 'beats_resampled','per_beat_anom','per_sample_anom', ...
                 'beat_anomaly_threshold','sample_anom_threshold', ...
                 'beat_duration_sec','beat_noise_score','lead_name'};
    for k = 1:numel(must_have)
        f = must_have{k};
        if ~isfield(lead_data, f) || isempty(lead_data.(f))
            error('validate_lead_data_struct:MissingField', 'lead_data.%s is required by the project spec.', f);
        end
    end

    % fs
    if ~isscalar(lead_data.fs) || ~isfinite(lead_data.fs) || lead_data.fs <= 0
        error('validate_lead_data_struct:BadFs','lead_data.fs must be a positive scalar.');
    end

    % Shapes & orientation
    beat_start_idx    = lead_data.beat_start_idx(:);
    beat_end_idx      = lead_data.beat_end_idx(:);
    per_beat_anom     = lead_data.per_beat_anom(:);
    beat_duration_sec = lead_data.beat_duration_sec(:);
    beat_noise_score  = lead_data.beat_noise_score(:);

    B = numel(beat_start_idx);
    if any([numel(beat_end_idx), numel(per_beat_anom), numel(beat_duration_sec), numel(beat_noise_score)] ~= B)
        error('validate_lead_data_struct:BeatVectorMismatch','Beat-aligned vectors must share length B.');
    end
    if B == 0
        error('validate_lead_data_struct:NoBeats','No beats available in lead_data (B=0).');
    end

    % Matrices
    per_sample_anom = lead_data.per_sample_anom;
    beats_resampled = lead_data.beats_resampled;
    if ~ismatrix(per_sample_anom) || ~ismatrix(beats_resampled)
        error('validate_lead_data_struct:BadDims','per_sample_anom and beats_resampled must be 2-D.');
    end
    [N1,B1] = size(per_sample_anom);
    [N2,B2] = size(beats_resampled);
    if N1 ~= N2 || B1 ~= B || B2 ~= B
        error('validate_lead_data_struct:ResampledShape','per_sample_anom and beats_resampled must be N×B with consistent B.');
    end

    % Ranges
    if any(any(~isfinite(per_sample_anom) | per_sample_anom < 0 | per_sample_anom > 1))
        error('validate_lead_data_struct:BadPerSampleRange','per_sample_anom values must be finite in [0,1].');
    end
    if any(~isfinite(per_beat_anom) | per_beat_anom < 0 | per_beat_anom > 1)
        error('validate_lead_data_struct:BadPerBeatRange','per_beat_anom values must be finite in [0,1].');
    end

    % Beat index validity
    L_fil = numel(lead_data.filtered_signal);
    if any(beat_start_idx < 1 | beat_end_idx < 1 | beat_start_idx > L_fil | beat_end_idx > L_fil)
        error('validate_lead_data_struct:BeatIndexBounds','Beat indices must lie within filtered_signal bounds.');
    end
    if any(beat_end_idx < beat_start_idx)
        error('validate_lead_data_struct:BeatOrder','Each beat_end_idx must be >= beat_start_idx.');
    end
    if any(beat_start_idx(2:end) < beat_end_idx(1:end-1))
        error('validate_lead_data_struct:BeatOverlap','Beats must be strictly ordered and non-overlapping.');
    end

    if ~(ischar(lead_data.lead_name) || isstring(lead_data.lead_name)) || ...
            strlength(string(lead_data.lead_name)) == 0
        error('validate_lead_data_struct:MissingField', 'lead_data.lead_name is required by the project spec.');
    end
end
