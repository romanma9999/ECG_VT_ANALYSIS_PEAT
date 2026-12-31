function [runner_name, runner_path] = htm_resolve_native_runner(htm_cfg)
% HTM_RESOLVE_NATIVE_RUNNER - Resolve and cache native runner location.
% Reference: ./specs/core/input_spec.md
% MATLAB R2024b baseline.

persistent cached_key cached_runner_name cached_runner_path

runner_name = char(string(htm_cfg.matlab_mex_runner));
runner_dir = char(string(htm_cfg.matlab_mex_output_dir));
if strlength(string(runner_name)) == 0
    error('htm_ecg_record_process:HTMExecutionFailed', ...
        'cfg.htm.matlab_mex_runner must be a non-empty string.');
end
if strlength(string(runner_dir)) == 0
    error('htm_ecg_record_process:HTMExecutionFailed', ...
        'cfg.htm.matlab_mex_output_dir must be a non-empty path.');
end
runner_path = fullfile(runner_dir, [runner_name, '.', mexext]);
runner_key = [runner_name, '|', runner_path];

if ~isempty(cached_key) && strcmp(cached_key, runner_key)
    runner_name = cached_runner_name;
    runner_path = cached_runner_path;
    return;
end

if isfolder(runner_dir)
    addpath(runner_dir);
end
if ~isfile(runner_path)
    error('htm_ecg_record_process:HTMExecutionFailed', ...
        ['Native HTM runner is missing: %s. Build it manually with ', ...
         'build_htm_mex().'], runner_path);
end

cached_key = runner_key;
cached_runner_name = runner_name;
cached_runner_path = runner_path;
end
