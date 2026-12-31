function value = policy_pipeline_stage_entrypoint(stage, id, varargin)
% POLICY_PIPELINE_STAGE_ENTRYPOINT Canonical registry-backed stage dispatch.
% Reference: ./specs/core/input_spec.md and ./specs/core/error_handling_rules.md.

switch char(string(stage))
    case 'score_source'
        require_argument_count(varargin, 1, stage);
        detector_result = validate_normalized_detector_result(varargin{1});
        match = strcmp({detector_result.score_sources.source_id}, char(string(id)));
        if nnz(match) ~= 1
            error('policy_pipeline_stage_entrypoint:MissingScoreSource', ...
                'Detector result does not contain score source %s.', char(string(id)));
        end
        value = detector_result.score_sources(find(match, 1, 'first'));
    case 'beat_reducer'
        require_argument_count(varargin, 4, stage);
        beat_thresholds = varargin{3};
        reducer_params = varargin{4};
        value = reduce_policy_pipeline_scores(varargin{1}, varargin{2}, id, ...
            beat_thresholds, reducer_params);
    case 'anomaly_decision_policy'
        require_argument_count(varargin, 4, stage);
        options = varargin{4};
        value = execute_anomaly_decision_policy(varargin{1}, varargin{2}, ...
            varargin{3}, id, options);
    case 'evidence_profile'
        require_argument_count(varargin, 2, stage);
        value = build_policy_evidence_result(varargin{1}, id, varargin{2});
    case 'decision_policy'
        require_argument_count(varargin, 3, stage);
        value = evaluate_policy_pipeline_decision(id, varargin{1}, ...
            varargin{2}, varargin{3});
    otherwise
        error('policy_pipeline_stage_entrypoint:UnsupportedStage', ...
            'Unsupported policy-pipeline stage: %s.', char(string(stage)));
end
end

function require_argument_count(values, minimum_count, stage)
if numel(values) < minimum_count
    error('policy_pipeline_stage_entrypoint:InvalidArguments', ...
        'Stage %s requires at least %d execution arguments.', ...
        char(string(stage)), minimum_count);
end
end
