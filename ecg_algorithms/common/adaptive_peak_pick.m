function r_idx = adaptive_peak_pick(y, fs, p)
% ADAPTIVE_PEAK_PICK - Adaptive threshold-based peak detection core.
% MATLAB R2024b baseline.
%
% Shared by ecg_lead_calc_beat_idxs, pleth_lead_calc_beat_idxs, and
% resp_lead_calc_beat_idxs. Detects peaks in a pre-processed envelope
% signal using an exponentially-weighted adaptive threshold.
%
% Inputs:
%   y  - (Nx1 double) pre-processed envelope / energy signal
%   fs - (scalar) sampling frequency (Hz)
%   p  - (struct) detector parameters with fields:
%          .adaptive_decay  - EWMA decay factor (default 0.995)
%          .min_rr_sec      - minimum RR interval (sec)
%          .refractory_sec  - refractory period (sec)
%          .max_rr_sec      - maximum RR interval (sec)
%
% Output:
%   r_idx - (Mx1) detected peak indices, unique and sorted

    y = y(:);
    N = numel(y);
    alpha = p.adaptive_decay;  % always set by lead_init_config
    rr_min = max(1, round(p.min_rr_sec * fs));
    refr   = max(1, round(p.refractory_sec * fs));
    rr_max = round(p.max_rr_sec * fs);

    thr = 0;
    pk_ewma = 0;
    last_idx = -Inf;
    r_idx = zeros(0,1);

    for i = 1:N
        val = y(i);
        pk_ewma = max(val, alpha*pk_ewma + (1-alpha)*val);
        if thr == 0
            thr = 0.3 * pk_ewma;
        else
            thr = 0.9*thr + 0.1*(0.3*pk_ewma);
        end

        if i - last_idx >= refr && val > thr
            look = min(N, i + max(1, round(0.05*fs))); % ~50 ms lookahead (streaming-safe)
            [~, rel] = max(y(i:look));
            cand = i + rel - 1;

            if ~isempty(r_idx)
                if cand - r_idx(end) < rr_min
                    continue;
                end
                if cand - r_idx(end) > max(rr_max, refr)
                    % allow long gaps
                end
            end

            r_idx(end+1,1) = cand; %#ok<AGROW>
            last_idx = cand;
        end
    end

    r_idx = unique(r_idx(r_idx>=1 & r_idx<=N));
end
