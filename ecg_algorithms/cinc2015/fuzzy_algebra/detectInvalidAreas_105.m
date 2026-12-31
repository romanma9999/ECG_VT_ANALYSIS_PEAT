function invalids = detectInvalidAreas_105( inputSignals,description )
%UNTITLED Summary of this function goes here
%   Detailed explanation goes here


channels = length(description);

% Invalidita oblastí
invalids = zeros(length(inputSignals),channels);

drawFig = false;

if drawFig
figure('name','Invalid oblasti');
hold on
end

for s=1:channels
%    vyřeším název kanálu a určím, do které kategorie spadá
   if (isECGChannel(description(s)))
       strc = strjoin({'Channel ',description{s},' is ECG channel'});

       singleSignal = inputSignals(:,s);
       resultSignal = validityTest_105(singleSignal,-7,7,0.005,8,0.02,0);
%

if drawFig
       subplot(4,1,s)
       area (resultSignal)
       title(description{s})
end
       invalids(:,s) = resultSignal;
%        disp (strc);
   end

   if  (isBPChannel(description(s)))
       strc = strjoin({'Channel ',description{s},' is BP channel'});

       singleSignal = inputSignals(:,s);
       resultSignal = validityTest_105(singleSignal,0,300,0.0001,250,0,0);
if drawFig
       subplot(4,1,s)
       area (resultSignal)
       title(description{s})
end
       invalids(:,s) = resultSignal;
%        disp (strc);

   end

   if (isPLETHChannel(description(s)))
       strc = strjoin({'Channel ',description{s},' is PLETH channel'});

       singleSignal = inputSignals(:,s);
       resultSignal = validityTest_105(singleSignal,-6,6,0.005,7,0,0); %,-6,6,0.0001,7,0,0)
if drawFig
       subplot(4,1,s)
       area (resultSignal)
       title(description{s})
end
       invalids(:,s) = resultSignal;
%        disp (strc);
   end
end

if drawFig
hold off
end

end
