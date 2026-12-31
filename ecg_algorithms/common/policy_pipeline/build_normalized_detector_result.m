function result = build_normalized_detector_result(payload)
% BUILD_NORMALIZED_DETECTOR_RESULT Construct the shared detector boundary.
result = normalized_detector_result_contract('create', payload);
end
