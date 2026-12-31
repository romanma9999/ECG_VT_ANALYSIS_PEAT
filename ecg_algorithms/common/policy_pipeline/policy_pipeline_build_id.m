function id = policy_pipeline_build_id(kind, components)
% POLICY_PIPELINE_BUILD_ID Build readable current-run identifiers without hashes.
if nargin < 2
    components = {};
end
parts = [{char(string(kind))}, cellstr(string(components(:).'))];
for idx = 1:numel(parts)
    part = regexprep(strtrim(parts{idx}), '[^A-Za-z0-9_.-]+', '-');
    part = regexprep(part, '^-+|-+$', '');
    if isempty(part)
        error('policy_pipeline_build_id:EmptyComponent', ...
            'Identifier components must contain readable text.');
    end
    if ~isempty(regexp(part, '^[0-9a-fA-F]{32,}$', 'once'))
        error('policy_pipeline_build_id:UnreadableId', ...
            'Policy-pipeline identifier components must not be hashes.');
    end
    parts{idx} = part;
end
id = strjoin(parts, '__');
if ~is_readable_policy_pipeline_id(id)
    error('policy_pipeline_build_id:UnreadableId', ...
        'Policy-pipeline identifiers must be readable and must not be hashes.');
end
end
