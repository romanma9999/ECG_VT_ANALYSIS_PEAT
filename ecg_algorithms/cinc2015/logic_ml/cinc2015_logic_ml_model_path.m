function model_path = cinc2015_logic_ml_model_path(file_name)
% CINC2015_LOGIC_ML_MODEL_PATH Resolve vendored model/dependency files.
% Reference: ./specs/core/input_spec.md
% MATLAB R2024b baseline.

if ~(ischar(file_name) || (isstring(file_name) && isscalar(file_name))) || ...
        strlength(strtrim(string(file_name))) == 0
    error('cinc2015_logic_ml_model_path:InvalidFileName', ...
        'file_name must be a non-empty character vector or string scalar.');
end

model_path = fullfile(fileparts(mfilename('fullpath')), char(string(file_name)));
if exist(model_path, 'file') ~= 2
    error('cinc2015_logic_ml_model_path:MissingDependency', ...
        'CINC2015 logic/ML dependency is missing: %s.', model_path);
end
end
