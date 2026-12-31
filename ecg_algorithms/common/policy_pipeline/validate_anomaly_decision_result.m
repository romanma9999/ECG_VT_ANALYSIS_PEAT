function result = validate_anomaly_decision_result(result, varargin)
% VALIDATE_ANOMALY_DECISION_RESULT Validate the shared anomaly-decision boundary.
result = anomaly_decision_result_contract('validate', result, varargin{:});
end
