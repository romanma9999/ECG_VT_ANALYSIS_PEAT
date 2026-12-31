function tf = is_readable_policy_pipeline_id(value)
% IS_READABLE_POLICY_PIPELINE_ID True for readable non-hash identifiers.
text = char(string(value));
tf = ~isempty(regexp(text, '^[A-Za-z0-9][A-Za-z0-9_.:-]*(?:__[A-Za-z0-9][A-Za-z0-9_.:-]*)*$', 'once'));
if ~tf
    return;
end
parts = strsplit(text, '__');
tf = ~any(cellfun(@(part) ~isempty(regexp(part, '^[0-9a-fA-F]{32,}$', 'once')), ...
    parts));
end
