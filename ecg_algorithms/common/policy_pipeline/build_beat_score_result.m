function result = build_beat_score_result(payload, varargin)
% BUILD_BEAT_SCORE_RESULT Construct reusable per-lead beat scores.
result = beat_score_result_contract('create', payload, varargin{:});
end
