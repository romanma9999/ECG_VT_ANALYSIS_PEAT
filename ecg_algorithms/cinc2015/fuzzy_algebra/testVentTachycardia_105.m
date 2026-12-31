function [result, telemetry] = testVentTachycardia_105( chanResults,signals,invalids, description, options )
% Modified 2026-12-31 to support a variable interval with both endpoints included.
windowSamples = size(signals,1) - 1;

if nargin < 5 || isempty(options)
    options = struct();
end
regular_activity_policy = get_option_text(options, ...
    'regular_activity_policy', 'f0_suppress');

result = false;
telemetry = empty_vt_telemetry();

finalResult = zeros(windowSamples,1);

titAdd = ' (regular process)';

% prohled�me kan�ly, zda n�hodou n�jak� z nich nen� p�eci jen zdrav�. V tom
% p��pad� se to cel� zru��. Volan� funkce je m�rn�j�� varianta
% isRegularActivity

% totalLF = 0;

for c=1:size(chanResults,2)
    [regular_activity, regular_detail] = ventIsRegularActivity( ...
        chanResults(c).rr,invalids(:,c),description(c),chanResults(c).lfMaxLength);
    regular_detail.channel_index = c;
    regular_detail.channel = char(string(description(c)));
    telemetry.regular_activity(c) = regular_detail;
    if regular_activity && strcmp(regular_activity_policy, 'f0_suppress')
        result = true;
        finalResult = ones(windowSamples,1).*(-1)+finalResult;
        titAdd = ' (isReg accelerator)';
    end


%        if (~isnan(chanResults(c).lfMaxLength))
%          totalLF = totalLF+chanResults(c).lfMaxLength;
%        end

end

%kontroln� sou�et MAXLF. Toto je hodn� hooopy. Bastl jako hrom.
% LFlimit = 16;
% if totalLF>LFlimit
%     finalResult = ones(windowSamples,1);
%     titAdd = ' (LF limit accelerator)';
%     result = true;
% end


if (result==false) %prov�d�m to pouze tehdy, pokud nen� n�jak� kan�l zdrav�
%smy�ka prhled�vac�ho okna s d�lkou asystSamples

minQRScount=4; %pot�ebuji nejm�n� 4 QRS koplexy skupiny 2
limitBPM=95;

for c=1:size(chanResults,2) %Iteruji p�es v�echny kan�ly

    if isECGChannel(description(c)) %Pouze pro ECG kan�ly
    for q=1:length(chanResults(c).qrs)-minQRScount %iteruji p�es v�echny QRS dan�ho kan�lu.
        if (chanResults(c).group(q)==0) %nejedn� se o QRS skupiny 2
            continue
        end

        groupQRSpos = chanResults(c).qrs(q:q+(minQRScount-1));

        %test, zda t�i n�sleduj�c� QRS jsou taky ze skupiny 2
        if min(chanResults(c).group(q:q+(minQRScount-1)))==0
            continue   %pokud ne, jdu na dal�� QRS
        end

        rrG2 = diff(groupQRSpos)/250;

        bpm = getBPM(rrG2);

        winStart = groupQRSpos(1);
        winEnd = groupQRSpos(minQRScount);



        score = bpm>limitBPM;

        cinv = sum(invalids(winStart:winEnd,c))/(winEnd-winStart);
        if (cinv>1)
              cinv = 1;
        end
        score = score*(1-cinv);
        telemetry.ecg_group2_events(end + 1) = struct( ... %#ok<AGROW>
            'channel_index', c, ...
            'channel', char(string(description(c))), ...
            'qrs_start', winStart, ...
            'qrs_end', winEnd, ...
            'bpm', bpm, ...
            'invalid_fraction', cinv, ...
            'score', score, ...
            'passed', logical(score > 0));

        finalResult(winStart:winEnd) =finalResult(winStart:winEnd)+ score; %finalResult(winStart:winEnd)+

    end
    else %pro ne ECG kan�ly
        if isBPChannel(description(c))

        winSize = 3;
        winSamples = winSize*250;
        winStep = 50;

        vtTrueRatio = 0.7;

        maxVR = 50;

        allVarRange = max(signals(:,c))-min(signals(:,c));

        for pos = 1:winStep:windowSamples-winSamples

            winStart = pos;
            winEnd = pos+winSamples;

            block = signals(winStart:winEnd,c);

            blockVarRange = max(block)-min(block);

            score = blockVarRange<(vtTrueRatio*allVarRange) && (blockVarRange<maxVR);

%             if (score==0)
%                 score = -1; %Zbab�l� �e�en�, aby to d�lalo m�� false
%                 negativ
%             end


            cinv = sum(invalids(winStart:winEnd,c))/(winEnd-winStart);
            if (cinv>1)
              cinv = 1;
            end
            score = score*(1-cinv);
            telemetry.abp_low_variation_events(end + 1) = struct( ... %#ok<AGROW>
                'channel_index', c, ...
                'channel', char(string(description(c))), ...
                'window_start', winStart, ...
                'window_end', winEnd, ...
                'block_variation_range', blockVarRange, ...
                'all_variation_range', allVarRange, ...
                'invalid_fraction', cinv, ...
                'score', score, ...
                'passed', logical(score > 0));

            finalResult(winStart:winEnd) = finalResult(winStart:winEnd)+score;

        end


        end

    end
end


end




result = max(finalResult)>0;
telemetry.final_result_vector = finalResult;
telemetry.final_result_max = max(finalResult);
telemetry.result = logical(result);

if doPictures

    str = ' False alarm';
    bckColor = [0.8 0.8 0.9];

    if (result)
        str =' True alarm';
         bckColor = [0.9 0.8 0.8];
    end
    area(finalResult,'FaceColor',bckColor,'edgecolor',bckColor);
    title(['Ventricular tachycardia test : ',str,titAdd]);
end

end

function telemetry = empty_vt_telemetry()
telemetry = struct( ...
    'result', false, ...
    'regular_activity', repmat(struct( ...
        'channel_index', 0, ...
        'channel', '', ...
        'stage', 'vt_internal_regular_activity_105', ...
        'passed', false, ...
        'regular_activity_pass', false, ...
        'rr_count', 0, ...
        'bpm', NaN, ...
        'rr_std_sec', NaN, ...
        'time_coverage_sec', NaN, ...
        'invalid_burden', NaN, ...
        'lf_ok', false, ...
        'lf_max_length', NaN, ...
        'channel_quality', 0, ...
        'baseline_stability', 0), 1, 0), ...
    'ecg_group2_events', repmat(struct( ...
        'channel_index', 0, ...
        'channel', '', ...
        'qrs_start', NaN, ...
        'qrs_end', NaN, ...
        'bpm', NaN, ...
        'invalid_fraction', NaN, ...
        'score', NaN, ...
        'passed', false), 1, 0), ...
    'abp_low_variation_events', repmat(struct( ...
        'channel_index', 0, ...
        'channel', '', ...
        'window_start', NaN, ...
        'window_end', NaN, ...
        'block_variation_range', NaN, ...
        'all_variation_range', NaN, ...
        'invalid_fraction', NaN, ...
        'score', NaN, ...
        'passed', false), 1, 0), ...
    'final_result_vector', [], ...
    'final_result_max', NaN);
end

function [result, detail] = ventIsRegularActivity(RRs, invalid, desc, maxLF)

result = false;
detail = ventRegularActivityDetail(RRs, invalid, desc, maxLF, NaN, true);

if (length(RRs)>2)

bpm = getBPM(RRs);

stdev = std(RRs);

timeSum = sum(RRs);


bpmLowLimit = 35; %nejmen�� BPM, kter� je pova�ovan� za vyhovuj�c�
bpmHighLimit = 95; %nejvy��� BPM, pova�ovan� za vyhovuj�c�.

sumLimit=7; % kolik �asu mus� b�t pokryto QRS zna�kami

stdevLimit = 0.1; %kolik mus� b�t maxim�ln� stdev

LFok = true; %Kontrola na d�lku LF oblasti. Upla�nuje se jen p�i testov�n� ECG kan�l�
if (isECGChannel(desc))
    LFok = maxLF<2*mean(RRs);
end

result = (bpm>bpmLowLimit) && (bpm<bpmHighLimit) && (timeSum>sumLimit) && (stdev<stdevLimit) && (sum(invalid)==0 && LFok);
detail = ventRegularActivityDetail(RRs, invalid, desc, maxLF, stdevLimit, LFok);
detail.bpm = bpm;
detail.rr_std_sec = stdev;
detail.time_coverage_sec = timeSum;
detail.passed = logical(result);
detail.regular_activity_pass = logical(result);

if timeSum>8 && length(RRs)>9 && stdev<0.01
    result = true;
    detail.passed = true;
    detail.regular_activity_pass = true;
end

end

end

function detail = ventRegularActivityDetail(RRs, invalid, desc, maxLF, stdevLimit, lf_ok)
rr = double(RRs(:));
rr = rr(isfinite(rr) & rr > 0);
invalid = double(invalid(:) ~= 0);
if isempty(invalid)
    invalid_burden = 0;
else
    invalid_burden = mean(invalid);
end
if isempty(rr)
    bpm = NaN;
    rr_std = NaN;
    time_coverage = 0;
else
    bpm = getBPM(rr);
    rr_std = std(rr);
    time_coverage = sum(rr);
end
if ~(islogical(lf_ok) || isnumeric(lf_ok))
    lf_ok = false;
end
if isfinite(stdevLimit) && stdevLimit > 0 && isfinite(rr_std)
    baseline_stability = max(0, min(1, 1 - rr_std / stdevLimit));
else
    baseline_stability = 0;
end
channel_quality = min([1, max(0, min(1, numel(rr) / 3)), ...
    max(0, min(1, time_coverage / 7)), max(0, min(1, 1 - invalid_burden)), ...
    double(logical(lf_ok))]);
detail = struct( ...
    'channel_index', 0, ...
    'channel', char(string(desc)), ...
    'stage', 'vt_internal_regular_activity_105', ...
    'passed', false, ...
    'regular_activity_pass', false, ...
    'rr_count', numel(rr), ...
    'bpm', bpm, ...
    'rr_std_sec', rr_std, ...
    'time_coverage_sec', time_coverage, ...
    'invalid_burden', invalid_burden, ...
    'lf_ok', logical(lf_ok), ...
    'lf_max_length', double(maxLF), ...
    'channel_quality', channel_quality, ...
    'baseline_stability', baseline_stability);
end

function value = get_option_text(options, field_name, default_value)
value = default_value;
if isstruct(options) && isfield(options, field_name)
    value = char(lower(strtrim(string(options.(field_name)))));
end
if ~any(strcmp(value, {'f0_suppress', 'observe_only'}))
    error('testVentTachycardia_105:BadRegularActivityPolicy', ...
        'regular_activity_policy must be f0_suppress or observe_only.');
end
end
