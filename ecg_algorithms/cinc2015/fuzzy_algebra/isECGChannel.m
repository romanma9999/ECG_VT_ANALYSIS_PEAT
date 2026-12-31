function isECG=isECGChannel(testedName)
ecgFilter = strsplit('I V MCL');
    isECG=0;
    for m=1:length(ecgFilter)
        tmp_ind = strfind(testedName,ecgFilter{m});
        matInd = cell2mat(tmp_ind);
        if (~isempty(matInd))
            isECG = 1;
            break;
        end
    end
end
