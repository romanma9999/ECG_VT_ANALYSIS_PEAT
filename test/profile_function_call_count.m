function call_count = profile_function_call_count(callback, function_name)
% PROFILE_FUNCTION_CALL_COUNT Test-only runtime call-count instrumentation.

profile clear;
profile on;
cleanup_obj = onCleanup(@() profile('off')); %#ok<NASGU>
callback();
profile off;

profile_info = profile('info');
names = string({profile_info.FunctionTable.FunctionName});
calls = [profile_info.FunctionTable.NumCalls];
call_count = sum(calls(names == string(function_name)));
profile clear;
end
