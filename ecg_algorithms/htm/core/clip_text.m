function s = clip_text(s, n)
% CLIP_TEXT - Truncate text for concise error reporting.
if nargin < 2
    n = 800;
end
s = char(string(s));
if numel(s) > n
    s = [s(1:n), ' ...'];
end
end
