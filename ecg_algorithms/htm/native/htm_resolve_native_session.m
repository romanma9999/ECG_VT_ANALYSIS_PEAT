function session = htm_resolve_native_session(htm_cfg_or_session)
% HTM_RESOLVE_NATIVE_SESSION - Resolve cached native session for HTM bridge calls.

if isstruct(htm_cfg_or_session) && isfield(htm_cfg_or_session, 'runner_handle') && ...
        isa(htm_cfg_or_session.runner_handle, 'function_handle')
    session = htm_cfg_or_session;
    if ~isfield(session, 'runner_key') || isempty(session.runner_key)
        session.runner_key = [char(string(session.runner_name)), '|', char(string(session.runner_path))];
    end
    return;
end

persistent cached_key cached_session

[runner_name, runner_path] = htm_resolve_native_runner(htm_cfg_or_session);
runner_key = [runner_name, '|', runner_path];

if ~isempty(cached_key) && strcmp(cached_key, runner_key) && ~isempty(cached_session)
    session = cached_session;
    return;
end

cached_session = struct( ...
    'runner_name', runner_name, ...
    'runner_path', runner_path, ...
    'runner_key', runner_key, ...
    'runner_handle', str2func(runner_name));
cached_key = runner_key;
session = cached_session;
end
