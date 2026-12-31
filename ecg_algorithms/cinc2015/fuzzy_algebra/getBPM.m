function resultBPM = getBPM( RRs )
%UNTITLED Summary of this function goes here
%   Detailed explanation goes here

resultBPM = 0;
if (length(RRs)>1)


resultBPM =60/ mean(RRs);

end

end
