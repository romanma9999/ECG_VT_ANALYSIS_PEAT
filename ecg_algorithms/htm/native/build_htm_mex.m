function build_htm_mex()
% Build the Windows bridge and the included htm.core sources together.
native = fileparts(mfilename('fullpath'));
root = fileparts(fileparts(fileparts(native)));
core = fullfile(root,'external','htm.core');
src = fullfile(core,'src');
files = dir(fullfile(src,'**','*.cpp'));
sources = fullfile({files.folder},{files.name});
out = fullfile(native,'mex');
if ~isfolder(out), mkdir(out); end
pwdBefore = pwd; cd(root); restore = onCleanup(@() cd(pwdBefore));
sources = erase(sources,[root filesep]); src = fullfile('external','htm.core','src'); core = fileparts(src);
clear htm_ecgad_thin_bridge_mex_v2
opts = fullfile(matlabroot,'bin','win64','mexopts','msvcpp2019.xml');
mex('-f',opts,'-largeArrayDims','-DNTA_OS_WINDOWS', ...
    'COMPFLAGS=$COMPFLAGS /permissive- /std:c++17 /EHsc /Zc:__cplusplus', ...
    ['-I' src], ['-I' fullfile(core,'include')], ...
    fullfile('ecg_algorithms','htm','native','src','htm_ecgad_runner_mex.cpp'),sources{:}, ...
    'oldnames.lib','psapi.lib','ws2_32.lib','-outdir',out, ...
    '-output','htm_ecgad_thin_bridge_mex_v2');
end
