function mode_info = cinc2015_resolve_mode_info(record_input)
% CINC2015_RESOLVE_MODE_INFO Consume normalized CINC2015 runtime mode.
% Reference: ./specs/core/input_spec.md
% MATLAB R2024b baseline.

mode_info = struct( ...
    'mode', 'real_time', ...
    'mode_source', 'default_real_time', ...
    'mode_explicit', false, ...
    'schema_reference', './specs/core/input_spec.md');

if isstruct(record_input) && isfield(record_input, 'record_runtime') && ...
        isstruct(record_input.record_runtime) && ...
        isfield(record_input.record_runtime, 'cinc2015') && ...
        isstruct(record_input.record_runtime.cinc2015)
    mode_info = merge_mode_source(mode_info, record_input.record_runtime.cinc2015);
elseif isstruct(record_input) && isfield(record_input, 'record_decision_context') && ...
        isstruct(record_input.record_decision_context)
    ctx = record_input.record_decision_context;
    if isfield(ctx, 'cinc2015_mode')
        mode_info.mode = ctx.cinc2015_mode;
    end
    if isfield(ctx, 'cinc2015_mode_source')
        mode_info.mode_source = ctx.cinc2015_mode_source;
    end
    if isfield(ctx, 'cinc2015_mode_explicit')
        mode_info.mode_explicit = ctx.cinc2015_mode_explicit;
    end
end

mode_info.mode = normalize_mode(mode_info.mode);
mode_info.mode_source = char(string(mode_info.mode_source));
mode_info.mode_explicit = logical(mode_info.mode_explicit);
end

function mode_info = merge_mode_source(mode_info, source)
if isfield(source, 'mode')
    mode_info.mode = source.mode;
end
if isfield(source, 'mode_source')
    mode_info.mode_source = source.mode_source;
end
if isfield(source, 'mode_explicit')
    mode_info.mode_explicit = source.mode_explicit;
end
end

function mode = normalize_mode(value)
mode = lower(strtrim(char(string(value))));
switch mode
    case {'', 'real_time'}
        mode = 'real_time';
    case 'retrospective'
        mode = 'retrospective';
    otherwise
        error('cinc2015_resolve_mode_info:InvalidMode', ...
            ['record_runtime.cinc2015.mode must be ''real_time'' or ' ...
            '''retrospective''. See ./specs/core/input_spec.md.']);
end
end
