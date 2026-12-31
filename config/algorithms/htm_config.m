function cfg = htm_config(action, varargin)
% HTM_CONFIG Public HTM algorithm configuration API.
% Reference: ./specs/core/parameter_validation_rules.md
% MATLAB R2024b baseline.

if nargin < 1 || isempty(action)
    action = 'canonical_defaults';
end

action = lower(char(string(action)));
switch action
    case 'actions'
        cfg = {'policy_defaults', 'resolve_runtime', ...
            'learning_gate_defaults', 'validate_learning_gate', ...
            'canonical_defaults', 'canonical_normalize', 'canonical_validate', ...
            'canonical_hash'};
    case 'policy_defaults'
        cfg = shared('policy_defaults', varargin{:});
    case 'resolve_runtime'
        cfg = resolve_runtime_htm_cfg(varargin{:});
    case 'learning_gate_defaults'
        cfg = shared('learning_gate_defaults');
    case 'validate_learning_gate'
        cfg = shared('validate_learning_gate', varargin{:});
    case 'canonical_defaults'
        cfg = canonical_config_boundary(struct());
    case {'canonical_normalize', 'canonical_validate'}
        cfg = canonical_config_boundary(varargin{1});
    case 'canonical_hash'
        cfg = htm_config_hash(canonical_config_boundary(varargin{1}));
    otherwise
        error('htm_config:BadAction', ...
            'Unsupported htm_config action: %s', action);
end

function cfg = canonical_config_boundary(overrides)
% CANONICAL_CONFIG_BOUNDARY Normalize and validate the staged nested contract once.
cfg = normalize_htm_canonical_config(overrides, build_htm_canonical_defaults());
validated = validate_htm_config(cfg);
validated.learning.gate = shared('validate_learning_gate', ...
    validated.learning.gate, ...
    'cfg.htm.learning.gate');
cfg = validated;
end
end
