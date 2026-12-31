function result = validate_normalized_detector_result(result)
% VALIDATE_NORMALIZED_DETECTOR_RESULT Validate the shared detector boundary.
result = normalized_detector_result_contract('validate', result);
end
