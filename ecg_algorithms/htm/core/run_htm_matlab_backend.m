function [exec_result, runner_out] = run_htm_matlab_backend(input_data, htm_cfg)
% RUN_HTM_MATLAB_BACKEND - Coordinate MATLAB-native HTM backend execution.
%
% Algorithm ownership:
%   HTM core backend. This function is the boundary between record/lead
%   preparation and the native HTM bridge-backed execution loop.
%
% Role in flow:
%   htm_run_record_leads calls this after building runtime input. The return
%   struct mirrors the older runner contract: exec_result reports backend
%   status/log text and runner_out carries anomaly outputs.
%
% Inputs and outputs:
%   input_data follows the HTM runtime input contract and is validated by
%   htm_validate_runtime_input before execution. htm_cfg is normalized by
%   the canonical HTM configuration boundary upstream. runner_out is validated by
%   htm_validate_backend_output before success is reported.
%
% Algorithmic idea:
%   Profile the filtered signal, optionally tune HTM parameters, optionally
%   estimate delay encoding duration, then run htm_run_matlab_core.
%
% Invariants and side effects:
%   The native session is reset before each run. Errors are caught and
%   converted to exec_result.ok=false so record-level callers can include a
%   compact failure log. Native bridge and htm.core library behavior are
%   treated as black boxes. Reference: ./specs/core/input_spec.md.
% MATLAB R2024b baseline.

t_start = tic;
cmd_text = 'matlab-native-htm';
timings = struct();
runner_path = '';

try
    % Stage 1: Validate input and reset native HTM runtime state.
    htm_validate_runtime_input(input_data);

    % Runtime identity (runner availability is preflighted at record level).
    native_session = htm_resolve_native_session(htm_cfg);
    htm_reset_native_state(native_session);
    runner_name = char(string(native_session.runner_name));
    runner_path = char(string(native_session.runner_path));
    cmd_text = ['matlab-native-htm:', runner_name];

    % Stage 2: Profile input series used by encoder/runtime setup.
    [stage1_data, timings.stage1_profile_sec] = run_timed_stage( ...
        'stage1_profile', @() htm_stage1_profile(input_data.filtered_signal));

    % Stage 3: Optionally search parameters and profile delay encoding.
    phase_cfg = htm_cfg;
    runtime_ctx = struct('native_session', native_session);
    if phase_cfg.search_best_parameters && double(phase_cfg.channel_type) == 0
        [stage2_result, timings.stage2_search_sec] = run_timed_stage( ...
            'stage2_search', @() htm_stage2_best_params(input_data, phase_cfg, stage1_data, runtime_ctx));
        phase_cfg.window = stage2_result.best_window;
        phase_cfg.sdr_size = stage2_result.best_sdr_size;
    end

    if phase_cfg.encoding_duration_enabled && double(phase_cfg.encoding_duration_value) == 0
        [stage3_result, timings.stage3_profile_sec] = run_timed_stage( ...
            'stage3_profile', @() htm_stage3_profile(input_data, phase_cfg, stage1_data, runtime_ctx));
        phase_cfg.encoding_duration_value = stage3_result.max_encoding_duration;
        dh = double(stage3_result.delay_hist(:).');
        if numel(dh) >= 3 && dh(end) == 0.0 && dh(end-1) == 0.0 && dh(end-2) == 0.0
            runtime_ctx.delay_hist = dh;
        end
    end

    % Stage 4: Execute core HTM loop and validate backend output shape.
    runtime_ctx.max_records_to_run = numel(input_data.filtered_signal);
    [runner_out, timings.core_exec_sec] = run_timed_stage( ...
        'core_exec', @() htm_run_matlab_core(input_data, phase_cfg, stage1_data, runtime_ctx));
    htm_validate_backend_output(runner_out, runtime_ctx.max_records_to_run);

    % Stage 5: Build compact runner-style status text for callers.
    log_txt = build_success_log(runner_name, runner_path, runner_out, timings, htm_cfg);

    exec_result = struct( ...
        'ok', true, ...
        'exit_code', 0, ...
        'timed_out', false, ...
        'stdout', log_txt, ...
        'stderr', '', ...
        'elapsed_seconds', toc(t_start), ...
        'command', cmd_text, ...
        'timings', timings);
catch ME
    runner_out = struct([]);
    err_txt = sprintf([ ...
        'backend=matlab-native\n', ...
        'status=error\n', ...
        'error_id=%s\n', ...
        'runner_path=%s\n', ...
        '%s\n'], char(string(ME.identifier)), runner_path, ME.getReport('extended', 'hyperlinks', 'off'));
    exec_result = struct( ...
        'ok', false, ...
        'exit_code', 1, ...
        'timed_out', false, ...
        'stdout', err_txt, ...
        'stderr', ME.message, ...
        'elapsed_seconds', toc(t_start), ...
        'command', cmd_text, ...
        'timings', timings);
end
end

function [out, elapsed_sec] = run_timed_stage(stage_label, fn_handle)
% RUN_TIMED_STAGE - Run timed stage for ECG algorithm processing.
t_stage = tic;
out = run_stage(stage_label, fn_handle);
elapsed_sec = toc(t_stage);
end

function out = run_stage(stage_label, fn_handle)
% RUN_STAGE - Run stage for ECG algorithm processing.
try
    out = fn_handle();
catch ME
    wrapped = MException('htm_ecg_record_process:HTMExecutionFailed', ...
        '%s failed: %s', stage_label, ME.message);
    wrapped = addCause(wrapped, ME);
    throwAsCaller(wrapped);
end
end

function log_txt = build_success_log(runner_name, runner_path, runner_out, timings, htm_cfg)
% BUILD_SUCCESS_LOG - Build success log used by ECG algorithm processing.
diag_txt = char(string(runner_out.diagnostics));
verbose = logical(htm_cfg.verbose);
if verbose
    timing_txt = format_timings(timings);
else
    timing_txt = 'disabled';
end

log_txt = sprintf([ ...
    'backend=matlab-native\n', ...
    'runner=%s\n', ...
    'runner_path=%s\n', ...
    'status=ok\n', ...
    'timings=%s\n', ...
    'diagnostics=%s\n'], runner_name, runner_path, timing_txt, diag_txt);
end

function txt = format_timings(timings)
% FORMAT_TIMINGS - Support format timings within the ECG algorithm implementation.
fields = fieldnames(timings);
if isempty(fields)
    txt = 'none';
    return;
end
parts = strings(1, numel(fields));
for i = 1:numel(fields)
    parts(i) = sprintf('%s=%.6f', fields{i}, timings.(fields{i}));
end
txt = strjoin(cellstr(parts), ';');
end
