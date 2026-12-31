function [y, dur_sec, stats] = beat_to_fixed_length(beat_sig, fs, N, opts)
% BEAT_TO_FIXED_LENGTH  Uniformly resample a single ECG beat to fixed length.
%
%   [y, dur_sec, stats] = beat_to_fixed_length(beat_sig, fs, N, opts)
%
% Inputs:
%   beat_sig   - column or row vector of ONE already-filtered ECG beat.
%   fs         - sampling rate in Hz (default 125 if omitted/empty).
%   N          - desired output length in samples (default 256 if omitted/empty).
%   opts       - (optional) struct with fields:
%                  .normalize_amplitude (logical, default = false)
%                  .method              (char: 'pchip' [default] or 'linear')
%
% Outputs:
%   y        - N×1 vector: uniformly resampled beat over its native duration.
%   dur_sec  - original beat duration in seconds (numel(beat_sig)/fs).
%   stats    - struct of single-beat summary stats computed on the signal
%              actually used for resampling (normalized if enabled, else raw):
%              .min, .max, .ptp, .mean, .std, .rms, .median, .mad, .num_samples
%
% Notes:
%   - No warping or RR-aware allocation is applied — pure uniform resampling.
%   - No outlier protection; assumes beat_sig is already artifact-reduced.
%   - Requires only base MATLAB functions.

    % ---- Input normalization (caller always provides all 4 args with valid values) ----
    beat = beat_sig(:);  % ensure column vector
    M = numel(beat);

    % ---- Optional amplitude normalization (robust), OFF by default
    if opts.normalize_amplitude
        beat = beat - median(beat);
        scale = median(abs(beat)) / 0.6745;  % robust sigma
        if scale > 0
            beat = beat / scale;
        end
    end

    % ---- Original duration
    dur_sec = M / fs;

    % ---- Uniform resampling to N samples over native time span
    t  = (0:M-1).' / fs;                 % original sample times (s)
    tq = linspace(t(1), t(end), N).';    % query times (uniform over span)

    % interp1 requires strictly monotonic t, which it is
    y = interp1(t, beat, tq, char(opts.method));  % N×1

    % ---- Stats on the signal used for resampling (post-normalization if enabled)
    stats = struct();
    stats.min         = min(beat);
    stats.max         = max(beat);
    stats.ptp         = stats.max - stats.min;
    stats.mean        = mean(beat);
    stats.std         = std(beat, 0);             % population default (N-1)
    stats.rms         = sqrt(mean(beat.^2));
    stats.median      = median(beat);
    stats.mad         = median(abs(beat - stats.median));
    stats.num_samples = M;
end

% ------------------------------ EXAMPLE -----------------------------------
% Run this block to see the function in action.
% (Uncomment the next line or copy to a script.)
%
%{
% Synthetic single-beat example at 125 Hz
fs = 125;
t  = (0:1/fs:0.8).';            % ~0.8 s beat (~75 bpm)
% crude morphology: narrow R peak + broader P/T humps
beat_raw = 0.15*exp(-((t-0.12)/0.05).^2) ...  % P
         + 1.00*exp(-((t-0.40)/0.015).^2) ... % R
         + 0.25*exp(-((t-0.60)/0.07).^2);     % T
beat_raw = beat_raw + 0.01*randn(size(beat_raw));  % light noise

% Resample to fixed length
N = 256;
opts = struct('normalize_amplitude', false, 'method', 'pchip');
[y, dur_sec, stats] = beat_to_fixed_length(beat_raw, fs, N, opts);

fprintf('Original duration: %.3f s | N = %d\n', dur_sec, numel(y));
disp(stats);

% Plot: original vs. resampled on native time axis (overlay)
tq = linspace(t(1), t(end), N).';
figure('Color','w'); hold on; grid on;
plot(t, beat_raw, '-', 'LineWidth', 1);
plot(tq, y, '--', 'LineWidth', 1);
xlabel('Time (s)'); ylabel('Amplitude (a.u.)');
legend({'Original beat','Resampled (N=256)'}, 'Location','best');
title('Single-beat uniform resampling (no warping)');
%}
% --------------------------------------------------------------------------
