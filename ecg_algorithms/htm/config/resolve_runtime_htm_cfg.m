function htm_cfg = resolve_runtime_htm_cfg(record_runtime)
% RESOLVE_RUNTIME_HTM_CFG - Resolve cfg.htm from explicit record runtime context.

if nargin < 1 || isempty(record_runtime) || ~isstruct(record_runtime)
    error('htm_ecg_record_process:MissingRuntimeContext', ...
        ['HTM runtime context must be provided explicitly. Pass the record runtime ', ...
         'struct from run_dataset_record_analysis.m.']);
end

if isfield(record_runtime, 'processing_mode') && ...
        ~strcmpi(char(string(record_runtime.processing_mode)), 'htm')
    error('htm_ecg_record_process:MissingRuntimeContext', ...
        'HTM runtime context must have processing_mode=''htm''.');
end

if ~isfield(record_runtime, 'htm') || ~isstruct(record_runtime.htm) || ...
        ~isscalar(record_runtime.htm)
    error('htm_ecg_record_process:MissingCanonicalConfig', ...
        'record_runtime.htm must contain the validated canonical cfg.htm contract.');
end

htm_cfg = record_runtime.htm;
end
