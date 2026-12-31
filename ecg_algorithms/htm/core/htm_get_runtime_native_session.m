function native_session = htm_get_runtime_native_session(runtime_ctx_or_session, htm_cfg)
% HTM_GET_RUNTIME_NATIVE_SESSION - Resolve a native session from runtime override or cfg.
% Reference: ./specs/core/input_spec.md
% MATLAB R2024b baseline.

if nargin >= 1 && ~isempty(runtime_ctx_or_session)
    if isstruct(runtime_ctx_or_session) && isfield(runtime_ctx_or_session, 'native_session') && ...
            ~isempty(runtime_ctx_or_session.native_session)
        native_session = htm_resolve_native_session(runtime_ctx_or_session.native_session);
        return;
    end
    if isstruct(runtime_ctx_or_session) && isfield(runtime_ctx_or_session, 'runner_handle') && ...
            isa(runtime_ctx_or_session.runner_handle, 'function_handle')
        native_session = htm_resolve_native_session(runtime_ctx_or_session);
        return;
    end
end

native_session = htm_resolve_native_session(htm_cfg);
end
