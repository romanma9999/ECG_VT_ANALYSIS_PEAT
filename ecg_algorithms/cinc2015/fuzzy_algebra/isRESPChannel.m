function isRESP=isRESPChannel(testedName)
pressureFilter = strsplit('RESP');
    isRESP=0;
    for m=1:length(pressureFilter)
        tmp_ind = strfind(testedName,pressureFilter{m});
        matInd = cell2mat(tmp_ind);
        if (~isempty(matInd))
            isRESP = 1;
            break;
        end
    end
end
