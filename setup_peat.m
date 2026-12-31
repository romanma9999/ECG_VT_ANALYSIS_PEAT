function target = setup_peat()
% Install the pinned Windows MEX once, or use an existing local build.
assert(ispc && strcmp(mexext,'mexw64'),'PEAT:Platform','Windows x64 MATLAB is required.');
root = setup_path();
folder = fullfile(root,'ecg_algorithms','htm','native','mex');
if ~isfolder(folder), mkdir(folder); end
name = 'htm_ecgad_thin_bridge_mex_v2.mexw64';
target = fullfile(folder,name);
if ~isfile(target)
    url = ['https://github.com/romanma9999/ECG_VT_ANALYSIS_PEAT/releases/download/v1.0.0/' name];
    tmp = [tempname(folder) '.part'];
    cleanup = onCleanup(@() remove_partial(tmp));
    websave(tmp,url,weboptions('Timeout',120,'ContentType','binary'));
    bytes = java.nio.file.Files.readAllBytes(java.io.File(tmp).toPath());
    digest = java.security.MessageDigest.getInstance('SHA-256');
    hash = reshape(dec2hex(typecast(digest.digest(bytes),'uint8'),2).',1,[]);
    assert(strcmp(hash,'E4C7F7AF7D09C4AA7BCA5E932CD104DA2099E7BA92F92D7213F68E3CBBEFCFCD'), ...
        'PEAT:Download','Unexpected SHA-256 for the HTM release. Retry or build locally.');
    movefile(tmp,target);
end
addpath(folder);
assert(strcmpi(which('htm_ecgad_thin_bridge_mex_v2'),target),'PEAT:Path','Another HTM installation shadows %s.',target);
fprintf('Using %s\n',target);
end

function remove_partial(tmp)
if isfile(tmp), delete(tmp); end
end
