function varargout = htm_beat_segment_run_segments(varargin)
% HTM_BEAT_SEGMENT_RUN_SEGMENTS - Feed htm_beat_segment segment SDRs through native HTM TM.
% Reference: ./specs/core/input_spec.md and ./specs/core/error_handling_rules.md
%
% Batch wrapper:
%   [segment_scores, exec_result] = htm_beat_segment_run_segments(segment_active_idx, htm_cfg)
%
% Streaming lifecycle:
%   [ctx, exec_result] = htm_beat_segment_run_segments('start', htm_cfg)
%   [segment_scores, ctx, exec_result] = htm_beat_segment_run_segments('score', ctx, segment_active_idx, htm_cfg)
%   [segment_scores, ctx, exec_result] = htm_beat_segment_run_segments('score', ctx, segment_active_idx, htm_cfg, learn_enabled)
%   [ctx, exec_result] = htm_beat_segment_run_segments('learn', ctx, segment_active_idx, htm_cfg)
%   exec_result = htm_beat_segment_run_segments('finish', ctx)
%
% MATLAB R2024b baseline.

if nargin >= 1 && (ischar(varargin{1}) || (isstring(varargin{1}) && isscalar(varargin{1})))
    [varargout{1:nargout}] = dispatch_lifecycle_command(varargin{:});
else
    [varargout{1:nargout}] = run_segment_batch(varargin{:});
end
end

function varargout = dispatch_lifecycle_command(command, varargin)
% DISPATCH_LIFECYCLE_COMMAND - Expose explicit streaming runner lifecycle.
command = lower(char(string(command)));
switch command
    case 'start'
        require_nargin(numel(varargin), 1, 'start');
        [ctx, exec_result] = htm_beat_segment_start_session(varargin{1});
        varargout = {ctx, exec_result};
    case 'score'
        if numel(varargin) ~= 3 && numel(varargin) ~= 4
            error('htm_beat_segment_run_segments:BadLifecycleArity', ...
                'htm_beat_segment_run_segments command ''score'' received %d arguments; expected 3 or 4.', ...
                numel(varargin));
        end
        learn_enabled = true;
        if numel(varargin) == 4
            learn_enabled = varargin{4};
        end
        [segment_scores, ctx, exec_result, segment_diagnostics] = ...
            htm_beat_segment_score_segments(varargin{1}, varargin{2}, varargin{3}, learn_enabled);
        varargout = {segment_scores, ctx, exec_result};
        if nargout > 3
            varargout{4} = segment_diagnostics;
        end
    case 'learn'
        require_nargin(numel(varargin), 3, 'learn');
        [ctx, exec_result] = htm_beat_segment_learn_segments(varargin{1}, varargin{2}, varargin{3});
        varargout = {ctx, exec_result};
    case {'finish', 'cleanup'}
        require_nargin(numel(varargin), 1, command);
        exec_result = htm_beat_segment_finish_session(varargin{1});
        varargout = {exec_result};
    otherwise
        error('htm_beat_segment_run_segments:BadLifecycleCommand', ...
            'Unknown htm_beat_segment_run_segments lifecycle command: %s', command);
end
end

function require_nargin(actual_count, expected_count, command)
% REQUIRE_NARGIN - Validate lifecycle command arity.
if actual_count ~= expected_count
    error('htm_beat_segment_run_segments:BadLifecycleArity', ...
        'htm_beat_segment_run_segments command ''%s'' received %d arguments; expected %d.', ...
        command, actual_count, expected_count);
end
end

function [segment_scores, exec_result] = run_segment_batch(segment_active_idx, htm_cfg)
% RUN_SEGMENT_BATCH - Preserve existing batch API through streaming helpers.
t_start = tic;
ctx = [];
try
    [ctx, start_result] = htm_beat_segment_start_session(htm_cfg);
    if ~start_result.ok
        segment_scores = [];
        exec_result = with_elapsed(start_result, t_start);
        return;
    end

    [segment_scores, ctx, score_result] = htm_beat_segment_score_segments(ctx, segment_active_idx, htm_cfg);
    exec_result = with_elapsed(score_result, t_start);
    finish_result = htm_beat_segment_finish_session(ctx);
    if exec_result.ok && ~finish_result.ok
        exec_result = with_elapsed(finish_result, t_start);
    end
catch ME
    segment_scores = [];
    if ~isempty(ctx)
        htm_beat_segment_finish_session(ctx);
    end
    exec_result = make_exec_result(false, 1, ...
        sprintf('backend=matlab-native\nstatus=error\nerror_id=%s\n%s\n', ...
            char(string(ME.identifier)), ME.getReport('extended', 'hyperlinks', 'off')), ...
        ME.message, toc(t_start));
end
end

function [ctx, exec_result] = htm_beat_segment_start_session(htm_cfg)
% HTM_BEAT_SEGMENT_START_SESSION - Reset native state and create one TM context per lead.
t_start = tic;
ctx = struct('native_session', [], 'tm_handle', [], 'segment_count', 0, ...
    'learned_segment_count', 0, 'open', false);
try
    validate_runner_options(htm_cfg);
    native_session = htm_resolve_native_session(htm_cfg);
    htm_reset_native_state(native_session);

    profile = htm_beat_segment_profile();
    tm_cfg = htm_build_tm_cfg(profile.sdr_width, htm_cfg);
    tm_info = htm_native_call(native_session, 'tm_create', tm_cfg);
    ctx = struct( ...
        'native_session', native_session, ...
        'tm_handle', tm_info.handle, ...
        'segment_count', 0, ...
        'learned_segment_count', 0, ...
        'open', true);
    exec_result = make_exec_result(true, 0, ...
        'backend=matlab-native\nstatus=ok\nlifecycle=start\n', '', toc(t_start));
catch ME
    exec_result = exception_to_exec_result(ME, t_start);
end
end

function [segment_scores, ctx, exec_result, segment_diagnostics] = htm_beat_segment_score_segments(ctx, segment_active_idx, htm_cfg, learn_enabled)
% HTM_BEAT_SEGMENT_SCORE_SEGMENTS - Score segment SDRs without resetting native/TM state.
if nargin < 4 || isempty(learn_enabled)
    learn_enabled = true;
end
t_start = tic;
segment_scores = [];
segment_diagnostics = empty_segment_diagnostics(0);
try
    validate_stream_context(ctx);
    validate_segment_inputs(segment_active_idx, htm_cfg);

    n = numel(segment_active_idx);
    learn_mask = normalize_segment_learn_mask(learn_enabled, n);
    segment_scores = zeros(n, 1);
    segment_diagnostics = empty_segment_diagnostics(n);
    for i = 1:n
        active_idx = double(segment_active_idx{i}(:));
        predicted_idx = get_predicted_columns_or_empty(ctx.native_session, ctx.tm_handle);
        [segment_scores(i), overlap_count, predicted_set_size] = ...
            htm_beat_segment_score_prediction(active_idx, predicted_idx, htm_cfg.beat_segment);
        segment_diagnostics.active_count(i) = numel(active_idx);
        segment_diagnostics.predicted_set_size(i) = predicted_set_size;
        segment_diagnostics.prediction_overlap_count(i) = overlap_count;
        segment_diagnostics.learn_committed(i) = learn_mask(i);
        if learn_mask(i)
            htm_native_call(ctx.native_session, 'tm_compute', ctx.tm_handle, active_idx, true, false);
        end
    end

    ctx.segment_count = ctx.segment_count + n;
    ctx.learned_segment_count = ctx.learned_segment_count + nnz(learn_mask);
    exec_result = make_exec_result(true, 0, ...
        sprintf(['backend=matlab-native\nstatus=ok\nlifecycle=score\n', ...
            'segments=%d\nlearned_segments=%d\ntotal_segments=%d\ntotal_learned_segments=%d\n'], ...
            n, nnz(learn_mask), ctx.segment_count, ctx.learned_segment_count), '', toc(t_start));
catch ME
    exec_result = exception_to_exec_result(ME, t_start);
end
end

function [ctx, exec_result] = htm_beat_segment_learn_segments(ctx, segment_active_idx, htm_cfg)
% HTM_BEAT_SEGMENT_LEARN_SEGMENTS - Commit already-scored segment SDRs to native TM state.
t_start = tic;
try
    validate_stream_context(ctx);
    validate_segment_inputs(segment_active_idx, htm_cfg);

    n = numel(segment_active_idx);
    for i = 1:n
        active_idx = double(segment_active_idx{i}(:));
        htm_native_call(ctx.native_session, 'tm_compute', ctx.tm_handle, active_idx, true, false);
    end

    ctx.learned_segment_count = ctx.learned_segment_count + n;
    exec_result = make_exec_result(true, 0, ...
        sprintf(['backend=matlab-native\nstatus=ok\nlifecycle=learn\n', ...
            'segments=%d\ntotal_learned_segments=%d\n'], ...
            n, ctx.learned_segment_count), '', toc(t_start));
catch ME
    exec_result = exception_to_exec_result(ME, t_start);
end
end

function exec_result = htm_beat_segment_finish_session(ctx)
% HTM_BEAT_SEGMENT_FINISH_SESSION - Destroy TM state once after streaming completes.
t_start = tic;
try
    if isstruct(ctx) && isfield(ctx, 'open') && ctx.open && isfield(ctx, 'tm_handle') && ~isempty(ctx.tm_handle)
        htm_native_call(ctx.native_session, 'tm_destroy', ctx.tm_handle);
    end
    exec_result = make_exec_result(true, 0, ...
        'backend=matlab-native\nstatus=ok\nlifecycle=finish\n', '', toc(t_start));
catch ME
    exec_result = exception_to_exec_result(ME, t_start);
end
end

function predicted_idx = get_predicted_columns_or_empty(native_session, tm_handle)
% GET_PREDICTED_COLUMNS_OR_EMPTY - Return predicted columns or empty used by ECG algorithm processing.
try
    predicted_idx = double(htm_native_call(native_session, 'tm_get_predicted_columns', tm_handle));
catch ME
    if contains(ME.message, 'SDR has no dimensions')
        predicted_idx = zeros(0, 1);
        return;
    end
    rethrow(ME);
end
predicted_idx = predicted_idx(:);
end

function validate_segment_inputs(segment_active_idx, htm_cfg)
% VALIDATE_SEGMENT_INPUTS - Validate segment inputs before processing continues.
if ~iscell(segment_active_idx)
    error('htm_beat_segment_run_segments:BadSegments', ...
        'segment_active_idx must be a cell array of sparse index vectors.');
end
validate_runner_options(htm_cfg);
profile = htm_beat_segment_profile();
for i = 1:numel(segment_active_idx)
    idx = double(segment_active_idx{i}(:));
    if numel(idx) ~= profile.active_bits || ...
            numel(unique(idx)) ~= profile.active_bits || ...
            any(idx < 1 | idx > profile.sdr_width | idx ~= floor(idx))
        error('htm_beat_segment_run_segments:BadActiveBits', ...
            'Each segment must match the fixed profile active-bit geometry.');
    end
end
end

function validate_runner_options(htm_cfg)
% VALIDATE_RUNNER_OPTIONS - Validate beat-segment HTM runner options before native calls.
if ~isstruct(htm_cfg)
    error('htm_beat_segment_run_segments:BadConfig', ...
        'htm_cfg must be a struct.');
end
if ~isfield(htm_cfg, 'beat_segment') || ~isfield(htm_cfg.beat_segment, 'prediction_mode')
    error('htm_beat_segment_run_segments:MissingOptions', ...
        'cfg.beat_segment prediction options are required.');
end
end

function validate_stream_context(ctx)
% VALIDATE_STREAM_CONTEXT - Validate streaming context produced by start.
if ~isstruct(ctx) || ~isfield(ctx, 'open') || ~ctx.open || ...
        ~isfield(ctx, 'native_session') || ~isfield(ctx, 'tm_handle') || isempty(ctx.tm_handle)
    error('htm_beat_segment_run_segments:BadStreamContext', ...
        'htm_beat_segment_run_segments streaming context is not open.');
end
end

function learn_mask = normalize_segment_learn_mask(value, n)
% NORMALIZE_SEGMENT_LEARN_MASK - Resolve per-segment learning flags.
if nargin < 1 || isempty(value)
    value = true;
end
if ~(islogical(value) || isnumeric(value))
    error('htm_beat_segment_run_segments:BadLearnMask', ...
        'segment learn flag must be logical or numeric.');
end
if isnumeric(value) && any(~isfinite(value(:)))
    error('htm_beat_segment_run_segments:BadLearnMask', ...
        'segment learn flag must be finite.');
end
learn_mask = logical(value(:));
if isscalar(learn_mask)
    learn_mask = repmat(learn_mask, n, 1);
elseif numel(learn_mask) ~= n
    error('htm_beat_segment_run_segments:BadLearnMask', ...
        'segment learn mask must be scalar or match segment_active_idx length.');
end
end

function [score, overlap_count, predicted_set_size] = htm_beat_segment_score_prediction(active_idx, predicted_idx, vt_options)
% HTM_BEAT_SEGMENT_SCORE_PREDICTION - Support beat-segment HTM score prediction within the ECG algorithm implementation.
profile = htm_beat_segment_profile();
mode = lower(char(string(vt_options.prediction_mode)));
switch mode
    case 'threshold'
        if double(vt_options.prediction_threshold) <= 0
            predicted_set = (1:profile.sdr_width).';
        elseif double(vt_options.prediction_threshold) <= 1
            predicted_set = predicted_idx(:);
        else
            predicted_set = zeros(0, 1);
        end
    case 'top20'
        predicted_set = predicted_idx(1:min(profile.active_bits, numel(predicted_idx)));
    otherwise
        error('htm_beat_segment_run_segments:BadPredictionMode', ...
            'cfg.beat_segment.prediction_mode must be ''threshold'' or ''top20''.');
end

overlap_count = numel(intersect(active_idx(:), predicted_set(:)));
predicted_set_size = numel(predicted_set);
score = 1 - (double(overlap_count) / profile.active_bits);
score = min(max(score, 0), 1);
end

function diagnostics = empty_segment_diagnostics(n)
% EMPTY_SEGMENT_DIAGNOSTICS - Initialize per-segment diagnostics for record logs.
diagnostics = struct( ...
    'active_count', zeros(n, 1), ...
    'predicted_set_size', zeros(n, 1), ...
    'prediction_overlap_count', zeros(n, 1), ...
    'learn_committed', false(n, 1));
end

function exec_result = exception_to_exec_result(ME, t_start)
% EXCEPTION_TO_EXEC_RESULT - Convert guarded errors to compact execution result structs.
exec_result = make_exec_result(false, 1, ...
    sprintf('backend=matlab-native\nstatus=error\nerror_id=%s\n%s\n', ...
        char(string(ME.identifier)), ME.getReport('extended', 'hyperlinks', 'off')), ...
    ME.message, toc(t_start));
end

function exec_result = make_exec_result(ok, exit_code, stdout_text, stderr_text, elapsed_seconds)
% MAKE_EXEC_RESULT - Build exec_result compatible with htm_beat_segment_process_lead.
exec_result = struct( ...
    'ok', logical(ok), ...
    'exit_code', double(exit_code), ...
    'timed_out', false, ...
    'stdout', stdout_text, ...
    'stderr', stderr_text, ...
    'elapsed_seconds', elapsed_seconds);
end

function exec_result = with_elapsed(exec_result, t_start)
% WITH_ELAPSED - Update elapsed time for wrapper-level execution.
exec_result.elapsed_seconds = toc(t_start);
end
