function htm_reset_native_state(native_session)
% HTM_RESET_NATIVE_STATE - Best-effort reset of bridge registries before a new HTM run.

native_session = htm_resolve_native_session(native_session);
try
    htm_native_call(native_session, 'cleanup');
catch ME
    if is_unknown_bridge_command_error(ME)
        return;
    end
    wrapped = MException('htm_ecg_record_process:HTMNativeCleanupFailed', ...
        'HTM native cleanup failed (runner=%s, path=%s): %s', ...
        char(string(native_session.runner_name)), ...
        char(string(native_session.runner_path)), ...
        ME.message);
    wrapped = addCause(wrapped, ME);
    throwAsCaller(wrapped);
end
end

function tf = is_unknown_bridge_command_error(ME)
% IS_UNKNOWN_BRIDGE_COMMAND_ERROR - Support is unknown bridge command error within the ECG algorithm implementation.
msg = lower(char(string(ME.message)));
id = lower(char(string(ME.identifier)));
tf = contains(msg, 'unknown bridge command') || contains(msg, 'unknown command') || ...
    contains(id, 'unknowncommand');
end
