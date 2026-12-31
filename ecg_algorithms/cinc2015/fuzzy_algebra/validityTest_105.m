function result = validityTest_105(testedSignal, limitMin,limitMax,varrangeMin, varrangeMax, varrange2sMin, varrangeGlobalMax )
%UNTITLED4 Summary of this function goes here
%   Detailed explanation goes here


winSize = 200;
winStep = 200; %původně 10=>22% nespočteno   50=>10% nespočteno
invalidConnectSize=100;  % Pokud je poslední předchozí invalid oblast blíž, než tato hodnota a objeví se nový invalid, tak je mezera překlenuta invalid oblastí

result = zeros(size(testedSignal));

lastInvalidPosition = -invalidConnectSize-1;

% globalSTD = std(testedSignal);
%
% if isnan(globalSTD)
%     result = ones(size(testedSignal));
%     return;
% end

testStart=72000;

kTolerance = 0.1;
kBlockSize = 40;

dataHF = hobalka(testedSignal,250,70,90);

%test pro celých 10 sekund

winSize2s = 250;
winStep2s = 100;

for pos = testStart:winStep2s:(length(testedSignal)-winSize2s)

signal2s =  testedSignal(pos:pos+winSize2s);
range2s = max(signal2s)-min(signal2s);

if (range2s<varrange2sMin) || isnan(range2s)
     result (pos:pos+winSize2s) = 1;
 end
end

for pos=testStart:winStep:(length(testedSignal)-winSize)

    startIndex = pos;
    endIndex = pos+winSize;

    valid = 1; % 1= validní, zdravý signál; 0 = chybný, nevalidní signál

    block = testedSignal(startIndex:endIndex);

    blockMin = min(block);
    blockMax = max(block);
    varrange = blockMax-blockMin;

%     stdval = std(block);

    if (varrange==0) || isnan(varrange)
        valid = 0;
    end;

     if (blockMin<limitMin)
         valid = 0;
     end;
     if (blockMax>limitMax)
         valid = 0;
     end;

     if (varrange<varrangeMin)
         valid = 0;
     end;
     if (varrange>varrangeMax)
         valid = 0;
     end;

%     if (stdrangeMin~=stdrangeMax)
%       if (stdval<stdrangeMin*globalSTD)
% %           valid = 0;
%       end;
%
%       if (stdval>stdrangeMax*globalSTD)
% %           valid = 0;
%       end;
%     end

%  věc navíc ohledně zakmitání s velkou amplitudou
tL = blockMin + kTolerance*varrange;
tH = blockMin + (1-kTolerance)*varrange;

blockLeft = block(1:kBlockSize);
blockRight = block(winSize-kBlockSize:end);

%valid==1 v podmínkách níže je proto, aby se další podmínky prováděly jen tehdy, pokud
%je sample validní. V opačném případě to nemá smysl.

if (valid==1)&&((varrange>varrangeMax/10)&&(((min(blockRight)>tH)&&(max(blockLeft)<tL)) || ((min(blockLeft)>tH)&&(max(blockRight)<tL)))) %ochrana proti saturaci nahoře a dole
    valid = 0;
end

if (valid==1)&&((min(blockLeft)==max(blockLeft)) || (min(blockRight)==max(blockRight))) % ochrana proti zcela stejným opakujícím se hodnotám
    valid = 0;
end

if (valid==1)&&(min(dataHF(pos:pos+winSize)>0.005))  %ochrana proti rychlým kmitům min/max
    valid=0;
end

if (valid==1)&&((prctile(block,60)==blockMax)||(prctile(block,40)==blockMin)) %ochrana před kmitáním signálu na dvou hodnotách - zhruba
    valid = 0;
end

%    konec kontroly zakmitání

   if (valid==0)
            % jedná se o nevalidní oblast a musím ji vyplnit jedničkama
            result(startIndex:endIndex)= 1;

            lastInvalidDistance = pos-lastInvalidPosition;
            if lastInvalidDistance<invalidConnectSize
                result(lastInvalidPosition:pos)=1;
            end
            lastInvalidPosition=endIndex;
    end
end


%result = zeros(length(testedSignal));



end
