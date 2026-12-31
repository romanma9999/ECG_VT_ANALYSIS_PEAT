function out = lead_filter(lead_signal, lead_name, fs)
% LEAD_FILTER - Filter a lead with cutoff parameters selected from its lead name.
bad_sample_policy = 'strict';
bad_sample_policy = validatestring(bad_sample_policy, {'strict', 'repair'}, ...
    mfilename, 'bad_sample_policy');
prep = lead_preprocess_signal(lead_signal, lead_name, fs, bad_sample_policy);
out = prep.filtered_signal;
end
