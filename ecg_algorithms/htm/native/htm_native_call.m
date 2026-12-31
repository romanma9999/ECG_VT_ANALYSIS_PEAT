function varargout = htm_native_call(session, command, varargin)
% HTM_NATIVE_CALL - Dispatch a command through a resolved HTM native session.

session = htm_resolve_native_session(session);
try
    [varargout{1:nargout}] = session.runner_handle(command, varargin{:});
catch ME
    wrapped = MException('htm_ecg_record_process:HTMNativeCallFailed', ...
        'HTM native command ''%s'' failed (runner=%s, path=%s): %s', ...
        char(string(command)), char(string(session.runner_name)), ...
        char(string(session.runner_path)), ME.message);
    wrapped = addCause(wrapped, ME);
    throwAsCaller(wrapped);
end
end
