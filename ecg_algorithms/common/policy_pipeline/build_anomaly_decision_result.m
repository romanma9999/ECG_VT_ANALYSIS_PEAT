function result = build_anomaly_decision_result(payload, varargin)
% BUILD_ANOMALY_DECISION_RESULT Construct the shared anomaly-decision boundary.
result = anomaly_decision_result_contract('create', payload, varargin{:});
end
