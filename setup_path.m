function root = setup_path()
% Configure the local MATLAB paths without adding downloads or scratch work.
root = fileparts(mfilename('fullpath'));
for folder = ["config","datasets_adaptors","ecg_algorithms","pipeline","validation"]
    base = fullfile(root,folder);
    if isfolder(base), addpath(genpath(base)); end
end
end
