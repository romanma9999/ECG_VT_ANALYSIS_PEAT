function isBPP=isPLETHChannel(testedName)
pressureFilter = strsplit('PLETH');
    isBPP=0;
    for m=1:length(pressureFilter)
        tmp_ind = strfind(testedName,pressureFilter{m});
        matInd = cell2mat(tmp_ind);
        if (~isempty(matInd))
            isBPP = 1;
            break;
        end
    end
end
