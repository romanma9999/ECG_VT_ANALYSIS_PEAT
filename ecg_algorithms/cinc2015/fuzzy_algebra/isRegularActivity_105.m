function [result, telemetry] = isRegularActivity_105(RRs, invalid)
%UNTITLED2 Summary of this function goes here
%   Detailed explanation goes here

result = false;
telemetry = regular_activity_telemetry(RRs, invalid, NaN, true);

if (length(RRs)>2)

bpm = getBPM(RRs);

stdev = std(RRs);

timeSum = sum(RRs);


bpmLowLimit = 45; %nejmen�� BPM, kter� je pova�ovan� za norm�ln�
bpmHighLimit = 135; %nejvy��� BPM, pova�ovan� za norm�ln�

sumLimit=8; % kolik �asu mus� b�t pokryto QRS zna�kami

stdevLimit = 0.025; %kolik m��e b�t maxim�ln� stdev


result = (bpm>bpmLowLimit) && (bpm<bpmHighLimit) && (timeSum>sumLimit) && (stdev<stdevLimit) && (sum(invalid)==0);
telemetry = regular_activity_telemetry(RRs, invalid, stdevLimit, true);
telemetry.bpm = bpm;
telemetry.rr_std_sec = stdev;
telemetry.time_coverage_sec = timeSum;
telemetry.regular_activity_pass = logical(result);
telemetry.passed = logical(result);

end

end

function telemetry = regular_activity_telemetry(RRs, invalid, stdevLimit, lf_ok)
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
if isfinite(stdevLimit) && stdevLimit > 0 && isfinite(rr_std)
    baseline_stability = max(0, min(1, 1 - rr_std / stdevLimit));
else
    baseline_stability = 0;
end
channel_quality = min([1, max(0, min(1, numel(rr) / 3)), ...
    max(0, min(1, time_coverage / 8)), max(0, min(1, 1 - invalid_burden)), ...
    double(logical(lf_ok))]);
telemetry = struct( ...
    'channel_index', 0, ...
    'channel', '', ...
    'stage', 'pre_vt_guard_105', ...
    'passed', false, ...
    'regular_activity_pass', false, ...
    'rr_count', numel(rr), ...
    'bpm', bpm, ...
    'rr_std_sec', rr_std, ...
    'time_coverage_sec', time_coverage, ...
    'invalid_burden', invalid_burden, ...
    'lf_ok', logical(lf_ok), ...
    'lf_max_length', NaN, ...
    'channel_quality', channel_quality, ...
    'baseline_stability', baseline_stability);
end
