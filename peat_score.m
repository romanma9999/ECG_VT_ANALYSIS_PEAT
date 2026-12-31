function s = peat_score(truth,prediction)
% Counts, fractions and CinC score (0–100) for any selected set of rows.
arguments
    truth (:,1) {mustBeMember(truth,[0 1])}
    prediction (:,1) {mustBeMember(prediction,[0 1])}
end
assert(isequal(size(truth),size(prediction)),'PEAT:Size','Use one prediction per label.');
N = numel(truth);
TP = sum(truth & prediction);
TN = sum(~truth & ~prediction);
FP = sum(~truth & prediction);
FN = sum(truth & ~prediction);
accuracy = (TP+TN)/N;
sensitivity = TP/(TP+FN);
specificity = TN/(TN+FP);
precision = TP/(TP+FP);
falseAmongConfirmed = FP/(TP+FP);
trueAmongRejected = FN/(TN+FN);
F1 = 2*TP/(2*TP+FP+FN);
CinC = 100*(TP+TN)/(TP+TN+FP+5*FN);
s = table(N,TP,TN,FP,FN,accuracy,sensitivity,specificity,precision,F1,CinC, ...
    falseAmongConfirmed,trueAmongRejected);
end
