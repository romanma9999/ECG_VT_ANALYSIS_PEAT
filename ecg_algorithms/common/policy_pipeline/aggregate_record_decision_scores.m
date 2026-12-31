function result = aggregate_record_decision_scores(scores, method, quorum)
% AGGREGATE_RECORD_DECISION_SCORES Aggregate validated lead decision scores.
% Reference: ./specs/core/input_spec.md and ./specs/core/error_handling_rules.md.
% MATLAB R2024b baseline.

if nargin < 2 || isempty(method)
    method = 'maximum';
end
if nargin < 3 || isempty(quorum)
    quorum = 1;
end
if ~isnumeric(scores) || ~isvector(scores) || isempty(scores) || ...
        any(~isfinite(scores(:)) | scores(:) < 0 | scores(:) > 1)
    error('aggregate_record_decision_scores:InvalidScores', ...
        'scores must be a non-empty finite vector in [0,1].');
end
method = lower(strtrim(char(string(method))));
scores = double(scores(:));
if ~(isnumeric(quorum) && isscalar(quorum) && isfinite(quorum) && ...
        quorum >= 1 && quorum == fix(quorum))
    error('aggregate_record_decision_scores:InvalidQuorum', ...
        'quorum must be a positive integer.');
end

diagnostic = '';
switch method
    case 'maximum'
        value = max(scores);
    case {'second_highest', 'second-highest'}
        ordered = sort(scores, 'descend');
        value = ordered(min(2, numel(ordered)));
        if numel(ordered) == 1
            diagnostic = 'single_lead_fallback_to_sole_score';
        end
        method = 'second_highest';
    case {'quorum_minimum', 'quorum-minimum'}
        if quorum > numel(scores)
            error('aggregate_record_decision_scores:QuorumExceedsLeadCount', ...
                'quorum must not exceed the eligible lead count.');
        end
        ordered = sort(scores, 'descend');
        value = min(ordered(1:quorum));
        method = 'quorum_minimum';
    otherwise
        error('aggregate_record_decision_scores:UnsupportedMethod', ...
            ['method must be maximum, second_highest, or quorum_minimum; ' ...
             'no reliability-weighted owner exists in the active repository.']);
end

result = struct('method', method, 'quorum', double(quorum), ...
    'eligible_lead_count', numel(scores), 'score', double(value), ...
    'diagnostic', diagnostic);
end
