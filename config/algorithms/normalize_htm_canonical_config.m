function cfg = normalize_htm_canonical_config(overrides, defaults)
% NORMALIZE_HTM_CANONICAL_CONFIG Merge only known nested HTM fields deterministically.
% Reference: ./specs/core/parameter_validation_rules.md

if nargin < 1 || isempty(overrides)
    overrides = struct();
end
if nargin < 2 || isempty(defaults)
    defaults = build_htm_canonical_defaults();
end
if ~isstruct(overrides) || ~isscalar(overrides)
    error('htm_config:InvalidCanonicalOverride', ...
        'Canonical HTM overrides must be a scalar struct.');
end

cfg = merge_known_fields(defaults, overrides, 'cfg.htm');
cfg.variant = char(lower(string(cfg.variant)));
cfg.backend.kind = char(lower(string(cfg.backend.kind)));
cfg.backend.matlab.runner = char(string(cfg.backend.matlab.runner));
cfg.backend.matlab.compiler_shortname = char(string(cfg.backend.matlab.compiler_shortname));
cfg.backend.matlab.output_dir = char(string(cfg.backend.matlab.output_dir));
cfg.backend.native.include_dir = char(string(cfg.backend.native.include_dir));
cfg.backend.native.library_path = char(string(cfg.backend.native.library_path));

cfg.sample_stream.encoder.value_type = ...
    char(lower(string(cfg.sample_stream.encoder.value_type)));
cfg.sample_stream.encoder.encoding_type = ...
    char(lower(string(cfg.sample_stream.encoder.encoding_type)));
cfg.sample_stream.learning.freeze_type = ...
    char(lower(string(cfg.sample_stream.learning.freeze_type)));
cfg.sample_stream.learning.learn_type = ...
    char(lower(string(cfg.sample_stream.learning.learn_type)));
cfg.sample_stream.scoring.source = ...
    char(lower(string(cfg.sample_stream.scoring.source)));
cfg.sample_stream.aggregation = char(lower(string(cfg.sample_stream.aggregation)));
cfg.beat_segment.prediction.mode = ...
    char(lower(string(cfg.beat_segment.prediction.mode)));
cfg.beat_segment.aggregation = char(lower(string(cfg.beat_segment.aggregation)));
cfg.beat_segment.normalization.scope = ...
    char(upper(string(cfg.beat_segment.normalization.scope)));
end

function merged = merge_known_fields(defaults, overrides, path)
merged = defaults;
names = fieldnames(overrides);
for idx = 1:numel(names)
    name = names{idx};
    child_path = [path, '.', name];
    if ~isfield(defaults, name)
        error('htm_config:UnknownCanonicalField', ...
            'Unknown canonical HTM field: %s.', child_path);
    end
    if isstruct(defaults.(name)) && isscalar(defaults.(name))
        if ~isstruct(overrides.(name)) || ~isscalar(overrides.(name))
            error('htm_config:InvalidCanonicalOverride', ...
                '%s must be a scalar struct.', child_path);
        end
        merged.(name) = merge_known_fields(defaults.(name), overrides.(name), child_path);
    else
        merged.(name) = overrides.(name);
    end
end
end
