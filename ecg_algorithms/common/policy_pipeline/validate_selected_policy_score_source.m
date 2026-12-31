function source = validate_selected_policy_score_source(detector_result, source, caller_name)
% VALIDATE_SELECTED_POLICY_SCORE_SOURCE Confirm registry-selected detector evidence.
% Reference: ./specs/core/input_spec.md and ./specs/core/error_handling_rules.md.

if nargin < 3 || isempty(caller_name)
    caller_name = 'validate_selected_policy_score_source';
end
error_id = [char(string(caller_name)) ':InvalidScoreSource'];
required = {'source_id', 'input_domain', 'values_by_lead', ...
    'alignment_by_lead', 'diagnostics'};
if ~isstruct(source) || ~isscalar(source) || ~all(isfield(source, required))
    error(error_id, ...
        'The selected score source must be one complete detector score-source value.');
end

source_id = char(string(source.source_id));
match = strcmp({detector_result.score_sources.source_id}, source_id);
if nnz(match) ~= 1
    error(error_id, ...
        'The selected score source must identify one source in the detector result.');
end
canonical = detector_result.score_sources(find(match, 1, 'first'));
if ~isequaln(source, canonical)
    error(error_id, ...
        'The selected score source must match the detector-owned source value.');
end
source = canonical;
end
