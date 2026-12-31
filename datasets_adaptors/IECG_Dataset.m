classdef (Abstract) IECG_Dataset < handle
% IECG_Dataset - Abstract interface for ECG_EVAL dataset adaptors
% MATLAB R2024b baseline
% Specification version: 1.5 (2026-01-14)
%
% Required methods:
%   summary            = download_dataset(obj, opts)
%   name               = get_dataset_name(obj)
%   r_count            = get_records_count(obj)
%   codes              = get_annotation_codes_map(obj)
%   rec_name           = get_record_name(obj, r_idx)
%   signal_names       = get_signal_names(obj, r_idx)
%   samples_number     = get_record_samples_count(obj, r_idx, Fs)
%   siginfo            = get_record_siginfo(obj, r_idx)
%   [signal, an_start, an_end, an_code] = get_record_data(obj, r_idx, Fs, start_sample, end_sample, siginfo)

    methods (Abstract)
        % User-invoked manual download. Must be the ONLY place that can use network.
        % Inputs:
        %   opts : (optional) struct with fields:
        %     - mode: 'all' (default) | 'records'
        %     - record_indices: vector [1..r_count] (required if mode='records')
        %     - timeout_s: scalar double, default 45
        %     - max_retries: scalar integer, default 3
        %     - user_agent: char/string, default 'ECG_EVAL/1.1 (+MATLAB R2024b)'
        % Returns:
        %   summary : struct with fields:
        %     - files_fetched: integer count
        %     - bytes: total bytes downloaded
        %     - elapsed_s: elapsed time (may be NaN)
        %     - errors: string array of error messages
        summary = download_dataset(obj, opts)

        % Human-readable dataset name
        name = get_dataset_name(obj)

        % Total number of records (integer-valued double, >=1)
        r_count = get_records_count(obj)

        % Map of WFDB annotation codes -> descriptions
        % Returns table with columns: code, short_desc, full_desc
        codes = get_annotation_codes_map(obj)

        % Dataset-native record identifier (throws on bad index)
        rec_name = get_record_name(obj, r_idx)

        % Returns names of signals actually present in the record
        % (matches siginfo.Description, excludes any header-only channels)
        signal_names = get_signal_names(obj, r_idx)

        % Returns the record duration in samples at target Fs
        % Inputs:
        %   r_idx : integer in [1..r_count]
        %   Fs    : target sampling frequency, positive scalar (Hz)
        % Output:
        %   samples_number : scalar double, number of samples at Fs
        %     Duration in seconds = samples_number / Fs
        % Throws: BadRecordIndex, BadFs, NotDownloaded
        samples_number = get_record_samples_count(obj, r_idx, Fs)

        % Returns signal metadata for all channels (without loading signal data)
        % Returns NATIVE metadata only - no target Fs required
        % Inputs:
        %   r_idx : integer in [1..r_count]
        % Output:
        %   siginfo : Nx1 struct with fields:
        %               - Gain (double)
        %               - Description (char)  % canonical names: I, II, ..., V1..V6, RESP, PLETH, ...
        %               - Units (char)
        %               - NativeFs (double)
        %               - RecordName (char)
        % Throws: BadRecordIndex, NotDownloaded
        siginfo = get_record_siginfo(obj, r_idx)

        % Load and resample record data and aligned annotations
        % Inputs:
        %   r_idx        : integer in [1..r_count]
        %   Fs           : target sampling frequency, positive scalar (Hz)
        %   start_sample : (optional) integer, starting sample index (1-based, inclusive)
        %                  at target Fs. Default: 1 (beginning of record)
        %   end_sample   : (optional) integer, ending sample index (1-based, inclusive)
        %                  at target Fs. Default: [] (end of record)
        %   siginfo      : (optional) Nx1 struct, signal metadata from get_record_siginfo()
        %                  If provided, skips internal metadata loading for efficiency
        %                  Useful when calling get_record_data multiple times with different ranges
        % Outputs:
        %   signal   : LxN double (all channels, resampled to Fs)
        %              where L = end_sample - start_sample + 1
        %   an_start : Kx1 double (inclusive indices relative to returned signal, at Fs)
        %   an_end   : Kx1 double (inclusive indices relative to returned signal, at Fs;
        %              for point events an_end == an_start)
        %   an_code  : Kx1 array (char/string/categorical) - raw WFDB codes
        % Note: 
        %   - Sample range parameters operate on RESAMPLED coordinates (at target Fs)
        %   - Annotations are filtered to only include those overlapping the requested range
        %   - For signal metadata, use get_record_siginfo() which is more efficient
        % Throws: BadRecordIndex, BadFs, BadSampleRange, NotDownloaded, Desync, AnnMissing
        [signal, an_start, an_end, an_code] = get_record_data(obj, r_idx, Fs, start_sample, end_sample, siginfo)
    end

end
