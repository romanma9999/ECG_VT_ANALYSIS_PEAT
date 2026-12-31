function result = validate_beat_score_result(result, varargin)
% VALIDATE_BEAT_SCORE_RESULT Validate reusable per-lead beat scores.
result = beat_score_result_contract('validate', result, varargin{:});
end
