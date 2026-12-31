function htm_validate_backend_output(runner_out, expected_len)
% HTM_VALIDATE_BACKEND_OUTPUT - Validate the MATLAB/native HTM runner output.
% Reference: ./specs/core/input_spec.md
% MATLAB R2024b baseline.

if ~isstruct(runner_out)
    error('htm_ecg_record_process:HTMInvalidRunnerOutput', ...
        'HTM backend output must be a struct.');
end

if ~isfield(runner_out, 'anomaly_score')
    error('htm_ecg_record_process:HTMInvalidRunnerOutput', ...
        'HTM backend output must include anomaly_score.');
end

anomaly_score = double(runner_out.anomaly_score(:));
if numel(anomaly_score) ~= expected_len
    error('htm_ecg_record_process:HTMInvalidRunnerOutput', ...
        'HTM backend anomaly_score length (%d) must match expected length (%d).', ...
        numel(anomaly_score), expected_len);
end
if any(~isfinite(anomaly_score))
    error('htm_ecg_record_process:HTMInvalidRunnerOutput', ...
        'HTM backend anomaly_score values must be finite.');
end

if isfield(runner_out, 'anomaly_likelihood') && ~isempty(runner_out.anomaly_likelihood)
    anomaly_likelihood = double(runner_out.anomaly_likelihood(:));
    if numel(anomaly_likelihood) ~= expected_len
        error('htm_ecg_record_process:HTMInvalidRunnerOutput', ...
            'HTM backend anomaly_likelihood length (%d) must match expected length (%d).', ...
            numel(anomaly_likelihood), expected_len);
    end
    if any(~isfinite(anomaly_likelihood))
        error('htm_ecg_record_process:HTMInvalidRunnerOutput', ...
            'HTM backend anomaly_likelihood values must be finite.');
    end
end

if isfield(runner_out, 'diagnostics') && ~(ischar(runner_out.diagnostics) || isstring(runner_out.diagnostics))
    error('htm_ecg_record_process:HTMInvalidRunnerOutput', ...
        'HTM backend diagnostics must be text when provided.');
end
end
