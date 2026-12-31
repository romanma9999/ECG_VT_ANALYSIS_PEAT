function resolved = htm_resolve_record_strategy(record_runtime)
% HTM_RESOLVE_RECORD_STRATEGY Resolve one validated record strategy contract.
% Reference: ./specs/core/parameter_validation_rules.md

if nargin < 1 || isempty(record_runtime) || ~isstruct(record_runtime)
    error('htm_ecg_record_process:MissingRuntimeContext', ...
        'HTM runtime context must be provided explicitly.');
end

if ~isfield(record_runtime, 'htm') || ~isstruct(record_runtime.htm)
    error('htm_ecg_record_process:MissingCanonicalConfig', ...
        'record_runtime.htm must contain the canonical cfg.htm contract.');
end

resolved = htm_resolve_variant(record_runtime.htm);
switch resolved.variant
    case 'sample_stream'
        resolved.runtime_config = htm_sample_stream_runtime_config(resolved.config);
    case 'beat_segment'
        resolved.runtime_config = htm_beat_segment_runtime_config(resolved.config);
    otherwise
        error('htm_ecg_record_process:VariantNotAvailable', ...
            'HTM variant ''%s'' is not available in the common record root.', ...
            resolved.variant);
end
end
