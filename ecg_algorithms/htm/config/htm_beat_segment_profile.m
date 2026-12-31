function profile = htm_beat_segment_profile()
% HTM_BEAT_SEGMENT_PROFILE Own the fixed, versioned beat-segment geometry.

profile.name = 'beat_segment_fixed';
profile.version = 'v1';
profile.samples_per_beat = 250;
profile.segments_per_beat = 25;
profile.samples_per_segment = 10;
profile.sdr_width = 1000;
profile.active_bits = 20;
profile.scalar_width = profile.sdr_width / profile.samples_per_segment;
profile.active_bits_per_sample = profile.active_bits / profile.samples_per_segment;
profile.segment_score_shape = [profile.segments_per_beat, 1];
profile.sample_score_shape = [profile.samples_per_beat, 1];

if profile.samples_per_beat ~= ...
        profile.segments_per_beat * profile.samples_per_segment
    error('htm_beat_segment_profile:BadGeometry', ...
        'Beat samples must equal segments per beat times samples per segment.');
end
if profile.active_bits <= 0 || profile.active_bits > profile.sdr_width
    error('htm_beat_segment_profile:BadSdrGeometry', ...
        'Active bits must be positive and no greater than SDR width.');
end
if fix(profile.scalar_width) ~= profile.scalar_width || ...
        fix(profile.active_bits_per_sample) ~= profile.active_bits_per_sample
    error('htm_beat_segment_profile:BadDerivedGeometry', ...
        'Per-sample SDR geometry must be integral.');
end
end
