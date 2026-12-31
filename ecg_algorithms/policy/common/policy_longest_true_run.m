function longest_run = policy_longest_true_run(mask)
% POLICY_LONGEST_TRUE_RUN Longest consecutive true run in a logical vector.
% Reference: ./specs/core/input_spec.md
% MATLAB R2024b baseline.

if ~(islogical(mask) || isnumeric(mask))
    error('policy_longest_true_run:InvalidMask', ...
        'mask must be a logical or numeric vector.');
end
mask = logical(mask(:));
longest_run = 0;
current_run = 0;
for idx = 1:numel(mask)
    if mask(idx)
        current_run = current_run + 1;
        longest_run = max(longest_run, current_run);
    else
        current_run = 0;
    end
end
end
