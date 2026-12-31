function [beat_resampled, segment_active_idx, beat_duration_sec] = htm_beat_segment_encode_beats( ...
        filtered_signal, fs, beat_start_idx, beat_end_idx, htm_cfg, normalization_params)
% HTM_BEAT_SEGMENT_ENCODE_BEATS - Build one beat's 1000-bit/20-active segment SDRs.
%
% Algorithm ownership:
%   beat-segment HTM feature encoding. This helper bridges beat segmentation and native
%   HTM segment scoring.
%
% Role in flow:
%   Called by htm_beat_segment_process_lead after one beat boundary is mapped into the
%   filtered HTM domain. Returns one resampled beat for lead_data and the
%   active index cells consumed by htm_beat_segment_run_segments.
%
% Algorithmic idea:
%   Resample one beat to 250 samples, split it into 25 ten-sample segments,
%   encode each sample into scalar active bits, and permute segment-local
%   sparse indices into the 1000-bit segment SDR.
%
% Invariants and side effects:
%   beat_start_idx/beat_end_idx must already be in filtered_signal sample
%   coordinates. No native calls are made here. Reference: ./specs/core/input_spec.md.
% MATLAB R2024b baseline.

% Stage 1: Validate inputs and establish fixed beat-segment HTM encoding constants.
validate_encoder_inputs(filtered_signal, fs, beat_start_idx, beat_end_idx, htm_cfg);
if nargin < 6
    normalization_params = struct();
end

filtered_signal = double(filtered_signal(:));
beat_start_idx = double(beat_start_idx);
beat_end_idx = double(beat_end_idx);
profile = htm_beat_segment_profile();
N = profile.samples_per_beat;
segments_per_beat = profile.segments_per_beat;
samples_per_segment = profile.samples_per_segment;
scalar_width = profile.scalar_width;
active_per_sample = profile.active_bits_per_sample;
segment_width = profile.sdr_width;
active_per_segment = profile.active_bits;

permutations = build_segment_permutations(segment_width, segments_per_beat, htm_cfg.permutation_seed);
opts = struct('normalize_amplitude', false, 'method', 'pchip');

% Stage 2: Resample the beat and encode its 25 fixed segments.
beat = filtered_signal(beat_start_idx:beat_end_idx);
[resampled, beat_duration_sec] = beat_to_fixed_length(beat, fs, N, opts);
beat_resampled = resampled(:);
normalization_scope = get_normalization_scope(htm_cfg);

segment_active_idx = cell(segments_per_beat, 1);
normalized = normalize_resampled_beat(beat_resampled, normalization_scope, normalization_params);
for k = 1:segments_per_beat
    sample_range = (k - 1) * samples_per_segment + (1:samples_per_segment);
    sparse_idx = encode_segment(normalized(sample_range), scalar_width, active_per_sample);
    if numel(sparse_idx) ~= active_per_segment
        error('htm_beat_segment_encode_beats:BadActiveBits', ...
            'Each htm_beat_segment segment must match the fixed profile active-bit count.');
    end
    segment_active_idx{k} = permutations{k}(sparse_idx).';
end
end

function validate_encoder_inputs(filtered_signal, fs, beat_start_idx, beat_end_idx, htm_cfg)
% VALIDATE_ENCODER_INPUTS - Validate encoder inputs before processing continues.
if isempty(filtered_signal) || ~isnumeric(filtered_signal)
    error('htm_beat_segment_encode_beats:BadSignal', ...
        'filtered_signal must be a non-empty numeric vector.');
end
if ~(isscalar(fs) && isnumeric(fs) && isfinite(fs) && fs > 0)
    error('htm_beat_segment_encode_beats:BadFs', ...
        'fs must be a positive scalar.');
end
if ~(isscalar(beat_start_idx) && isnumeric(beat_start_idx) && isfinite(beat_start_idx) && beat_start_idx == floor(beat_start_idx))
    error('htm_beat_segment_encode_beats:BadBeatStart', ...
        'beat_start_idx must be a scalar integer.');
end
if ~(isscalar(beat_end_idx) && isnumeric(beat_end_idx) && isfinite(beat_end_idx) && beat_end_idx == floor(beat_end_idx))
    error('htm_beat_segment_encode_beats:BadBeatEnd', ...
        'beat_end_idx must be a scalar integer.');
end
if beat_start_idx < 1 || beat_end_idx < beat_start_idx || beat_end_idx > numel(filtered_signal)
    error('htm_beat_segment_encode_beats:BeatIndexBounds', ...
        'Beat indices must lie within filtered_signal bounds.');
end
if ~isstruct(htm_cfg)
    error('htm_beat_segment_encode_beats:BadConfig', ...
        'htm_cfg must be a struct.');
end
if ~isfield(htm_cfg, 'permutation_seed')
    error('htm_beat_segment_encode_beats:MissingPermutationSeed', ...
        'cfg.htm.permutation_seed is required.');
end
validate_normalization_config(htm_cfg);
end

function validate_normalization_config(htm_cfg)
% VALIDATE_NORMALIZATION_CONFIG - Enforce cfg.beat_segment normalization fields before encoding.
% Reference: ./specs/core/input_spec.md.
if ~isfield(htm_cfg, 'beat_segment') || ~isstruct(htm_cfg.beat_segment)
    error('htm_beat_segment_encode_beats:MissingNormalizationConfig', ...
        'cfg.beat_segment normalization options are required before beat-segment HTM beat encoding.');
end
if ~isfield(htm_cfg.beat_segment, 'lead_normalization_scope')
    error('htm_beat_segment_encode_beats:MissingLeadNormalizationScope', ...
        'cfg.beat_segment.lead_normalization_scope is required before beat-segment HTM beat encoding.');
end
scope = upper(string(htm_cfg.beat_segment.lead_normalization_scope));
if ~isscalar(scope) || ~ismember(scope, ["BEAT_LEVEL", "LEAD_LEVEL"])
    error('htm_beat_segment_encode_beats:BadLeadNormalizationScope', ...
        'cfg.beat_segment.lead_normalization_scope must be ''BEAT_LEVEL'' or ''LEAD_LEVEL''.');
end
if ~isfield(htm_cfg.beat_segment, 'warmup_beats')
    error('htm_beat_segment_encode_beats:MissingWarmupBeats', ...
        'cfg.beat_segment.warmup_beats is required before beat-segment HTM beat encoding.');
end
if ~(isscalar(htm_cfg.beat_segment.warmup_beats) && isnumeric(htm_cfg.beat_segment.warmup_beats) && ...
        isfinite(htm_cfg.beat_segment.warmup_beats) && htm_cfg.beat_segment.warmup_beats >= 0 && ...
        htm_cfg.beat_segment.warmup_beats == floor(htm_cfg.beat_segment.warmup_beats))
    error('htm_beat_segment_encode_beats:BadWarmupBeats', ...
        'cfg.beat_segment.warmup_beats must be a non-negative integer scalar beat count.');
end
end

function permutations = build_segment_permutations(width, count, seed)
% BUILD_SEGMENT_PERMUTATIONS - Build segment permutations used by ECG algorithm processing.
permutations = cell(count, 1);
for k = 1:count
    permutations{k} = htm_generate_deterministic_permutation(width, seed, k - 1);
end
end

function scope = get_normalization_scope(htm_cfg)
% GET_NORMALIZATION_SCOPE - Return the validated internal normalization scope.
scope = char(upper(string(htm_cfg.beat_segment.lead_normalization_scope)));
end

function normalized = normalize_resampled_beat(beat_resampled, scope, normalization_params)
% NORMALIZE_RESAMPLED_BEAT - Select beat-local or lead-level beat-segment HTM scaling.
switch scope
    case 'BEAT_LEVEL'
        normalized = normalize_beat_to_0_99(beat_resampled);
    case 'LEAD_LEVEL'
        validate_lead_normalization_params(normalization_params);
        normalized = normalize_beat_with_lead_range_to_0_99( ...
            beat_resampled, normalization_params.lead_min, normalization_params.lead_max);
    otherwise
        error('htm_beat_segment_encode_beats:BadLeadNormalizationScope', ...
            'cfg.beat_segment.lead_normalization_scope must be ''BEAT_LEVEL'' or ''LEAD_LEVEL''.');
end
end

function normalized = normalize_beat_to_0_99(beat)
% NORMALIZE_BEAT_TO_0_99 - Normalize beat to 0 99 while preserving behavior.
lo = min(beat);
hi = max(beat);
normalized = 99 .* (beat - lo) ./ (hi - lo + eps);
normalized = min(max(normalized, 0), 99);
end

function validate_lead_normalization_params(normalization_params)
% VALIDATE_LEAD_NORMALIZATION_PARAMS - Guard the internal lead-level min/max contract.
if ~isstruct(normalization_params) || ...
        ~isfield(normalization_params, 'lead_min') || ~isfield(normalization_params, 'lead_max') || ...
        ~(isscalar(normalization_params.lead_min) && isnumeric(normalization_params.lead_min)) || ...
        ~(isscalar(normalization_params.lead_max) && isnumeric(normalization_params.lead_max))
    error('htm_beat_segment_encode_beats:MissingLeadNormalizationParams', ...
        'LEAD_LEVEL normalization requires internal lead_min and lead_max parameters.');
end
if normalization_params.lead_max < normalization_params.lead_min
    error('htm_beat_segment_encode_beats:BadLeadNormalizationParams', ...
        'LEAD_LEVEL normalization requires lead_max >= lead_min.');
end
end

function normalized = normalize_beat_with_lead_range_to_0_99(beat, lo, hi)
% NORMALIZE_BEAT_WITH_LEAD_RANGE_TO_0_99 - Clamp to lead range before scaling.
beat = min(max(beat, lo), hi);
normalized = 99 .* (beat - lo) ./ (hi - lo + eps);
normalized = min(max(normalized, 0), 99);
end

function sparse_idx = encode_segment(values, scalar_width, active_per_sample)
% ENCODE_SEGMENT - Support encode segment within the ECG algorithm implementation.
sparse_idx = zeros(numel(values) * active_per_sample, 1);
for j = 1:numel(values)
    q = min(floor(values(j)), scalar_width - active_per_sample);
    q = max(0, q);
    base = (j - 1) * scalar_width;
    out_pos = (j - 1) * active_per_sample + (1:active_per_sample);
    sparse_idx(out_pos) = base + q + (1:active_per_sample);
end
sparse_idx = unique(sparse_idx, 'stable');
end
