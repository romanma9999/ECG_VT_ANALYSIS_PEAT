classdef dataset_adaptor_utilities
    % Shared I/O for the two alarm datasets.
    properties (Constant, Access = private)
        % Local reader and download settings
        SAMPLE_WINDOW_BUFFER_PERCENT = 0.10;  % 10% buffer for windowed loading
        DEFAULT_DOWNLOAD_TIMEOUT_S = 45;       % Network timeout for PhysioNet
        DEFAULT_MAX_RETRIES = 3;               % Retry attempts on download failure
        DEFAULT_USER_AGENT = 'ECG_EVAL/1.1 (+MATLAB R2024b)';
    end

    properties (Constant)
        % IECG_Dataset Error IDs (standardized across all adaptors)
        ERR_BAD_RECORD_INDEX = 'IECG_Dataset:BadRecordIndex';
        ERR_BAD_FS = 'IECG_Dataset:BadFs';
        ERR_BAD_SAMPLE_RANGE = 'IECG_Dataset:BadSampleRange';
        ERR_NOT_DOWNLOADED = 'IECG_Dataset:NotDownloaded';
        ERR_DESYNC = 'IECG_Dataset:Desync';
        ERR_ANN_MISSING = 'IECG_Dataset:AnnMissing';
        ERR_MIXED_FS = 'IECG_Dataset:MixedFs';
        ERR_NOT_FOUND = 'IECG_Dataset:NotFound';
    end

    methods (Static)
        function M_native = load_record_length_helper(rec_char)
            % Load record length from metadata (private helper)
            [~, M_native] = dataset_adaptor_utilities.load_record_length_metadata(rec_char);
        end

        function result = load_record_length_metadata_wrapper(rec_char)
            % Wrapper for load_record_length_metadata to return cell array
            [Fs_native, M_native] = dataset_adaptor_utilities.load_record_length_metadata(rec_char);
            result = {Fs_native, M_native};
        end

        function result = load_siginfo_with_channel_count_wrapper(rec_char)
            % Wrapper for load_siginfo_with_channel_count to return cell array
            [wfdb_siginfo, Fs_native, actual_nsig] = dataset_adaptor_utilities.load_siginfo_with_channel_count(rec_char);
            result = {wfdb_siginfo, Fs_native, actual_nsig};
        end


        function [signal, Fs, tm] = read_wfdb_signal(rec_char,signal_list,stop_sample,start_sample)
            % VTaC 1.0 only: multiplexed little-endian WFDB format 16.
            [info,Fs] = dataset_adaptor_utilities.parse_wfdb_header_metadata(rec_char);
            n = numel(info);
            gain = zeros(1,n);
            baseline = zeros(1,n);
            header = readlines([rec_char '.hea']);
            for k = 1:n
                parts = split(strtrim(header(k+1)));
                assert(parts(2)=="16",'PEAT:Format','Expected WFDB format 16.');
                pair = sscanf(char(info(k).Gain),'%f(%f)');
                gain(k) = pair(1);
                if numel(pair)>1
                    baseline(k) = pair(2);
                else
                    baseline(k) = str2double(parts(5));
                end
            end
            fid = fopen([rec_char '.dat'],'r','ieee-le');
            assert(fid>=0,'PEAT:Open','Cannot read %s.dat',rec_char);
            cleanup = onCleanup(@() fclose(fid));
            samples = fread(fid,Inf,'int16=>double');
            assert(numel(samples)==n*info(1).LengthSamples && all(gain>0), ...
                'PEAT:Data','Invalid gain or truncated record %s.',rec_char);
            if isempty(start_sample), start_sample=1; end
            if isempty(stop_sample), stop_sample=info(1).LengthSamples; end
            if isempty(signal_list), signal_list=1:n; end
            samples = reshape(samples,n,[])';
            samples(samples==-32768) = NaN;
            signal = round((samples-baseline)./gain,8);
            signal = dataset_adaptor_utilities.fill_nonfinite_signal(signal(start_sample:stop_sample,signal_list));
            tm = ((start_sample:stop_sample)'-1)/Fs;
        end
        function signal = fill_nonfinite_signal(signal)
            % Replace WFDB missing-sample placeholders before downstream filtering.

            if isempty(signal) || all(isfinite(signal(:)))
                return;
            end

            sample_idx = (1:size(signal, 1)).';
            for channel_idx = 1:size(signal, 2)
                values = signal(:, channel_idx);
                finite_mask = isfinite(values);
                if all(finite_mask)
                    continue;
                end
                if any(finite_mask)
                    values(~finite_mask) = interp1( ...
                        sample_idx(finite_mask), values(finite_mask), sample_idx(~finite_mask), ...
                        'linear', 'extrap');
                    if any(~isfinite(values))
                        finite_values = values(isfinite(values));
                        values(~isfinite(values)) = median(finite_values);
                    end
                else
                    values(:) = 0;
                end
                signal(:, channel_idx) = values;
            end
        end

        function summary = download_relative_files(data_dir, relative_files, mirrors, build_url_func, opts, dataset_name)
            % Download a list of relative dataset files into the local data directory.
            if nargin < 5 || isempty(opts), opts = struct(); end
            if nargin < 6, dataset_name = ""; end
            opts = dataset_adaptor_utilities.set_download_defaults(opts);

            if ~isfolder(data_dir)
                mkdir(data_dir);
            end

            files_fetched = 0;
            total_bytes = 0;
            errs = strings(0, 1);
            t0 = tic;

            if strlength(string(dataset_name)) > 0
                fprintf('Downloading dataset %s...\n', string(dataset_name));
            end

            if ischar(relative_files)
                relative_files = string({relative_files});
            elseif isstring(relative_files)
                relative_files = relative_files(:);
            else
                relative_files = string(relative_files(:));
            end

            for file_idx = 1:numel(relative_files)
                rel_file = relative_files(file_idx);
                dest = fullfile(data_dir, char(rel_file));
                dest_dir = fileparts(dest);
                if ~isempty(dest_dir) && ~isfolder(dest_dir)
                    mkdir(dest_dir);
                end
                if isfile(dest)
                    continue;
                end

                fprintf('[%d/%d] Downloading %s...\n', file_idx, numel(relative_files), rel_file);

                ok = false;
                final_error = "";
                for mirror_idx = 1:numel(mirrors)
                    try
                        url = build_url_func(mirrors(mirror_idx), rel_file);
                        opts_web = weboptions('Timeout', opts.timeout_s, 'UserAgent', opts.user_agent);
                        websave(dest, url, opts_web);
                        ok = true;
                        break;
                    catch ME
                        final_error = string(ME.message);
                    end
                end

                if ok
                    d = dir(dest);
                    total_bytes = total_bytes + d.bytes;
                    files_fetched = files_fetched + 1;
                else
                    errs(end+1) = sprintf('Failed %s : %s', rel_file, final_error); %#ok<AGROW>
                end
            end

            summary = struct( ...
                'files_fetched', files_fetched, ...
                'bytes', total_bytes, ...
                'elapsed_s', toc(t0), ...
                'errors', errs);
        end

        function relative_files = build_record_relative_files(records, record_indices, base_files, per_record_builder)
            % Build a unique stable list of dataset-relative files to download.

            if nargin < 3 || isempty(base_files)
                relative_files = strings(0, 1);
            elseif ischar(base_files)
                relative_files = string({base_files});
            elseif isstring(base_files)
                relative_files = base_files(:);
            else
                relative_files = string(base_files(:));
            end

            for idx = record_indices
                record_files = per_record_builder(records(idx));
                if ischar(record_files)
                    record_files = string({record_files});
                elseif isstring(record_files)
                    record_files = record_files(:);
                else
                    record_files = string(record_files(:));
                end
                relative_files = [relative_files; record_files]; %#ok<AGROW>
            end

            relative_files = unique(relative_files, 'stable');
        end

        function summary = download_records_with_builder(data_dir, records, record_indices, base_files, per_record_builder, mirrors, build_url_func, opts, dataset_name)
            % Resolve a dataset-specific file list and download it in one shared path.

            relative_files = dataset_adaptor_utilities.build_record_relative_files( ...
                records, record_indices, base_files, per_record_builder);
            summary = dataset_adaptor_utilities.download_relative_files( ...
                data_dir, relative_files, mirrors, build_url_func, opts, dataset_name);
        end

        function summary = download_record_suffix_dataset(data_dir, records, record_indices, base_files, record_suffixes, mirrors, build_url_func, opts, dataset_name)
            % Download datasets whose records map to fixed per-record file suffixes.

            record_suffixes = string(record_suffixes(:));
            summary = dataset_adaptor_utilities.download_records_with_builder( ...
                data_dir, records, record_indices, base_files, ...
                @(rec) rec + record_suffixes, ...
                mirrors, build_url_func, opts, dataset_name);
        end

        function summary = download_record_suffix_adaptor(data_dir, dataset_name, opts, records, base_files, record_suffixes, mirrors, build_url_func)
            % Shared wrapper for datasets with fixed per-record file suffixes.

            if nargin < 3 || isempty(opts)
                opts = struct();
            end
            opts = dataset_adaptor_utilities.set_download_defaults(opts);
            record_indices = dataset_adaptor_utilities.resolve_download_record_indices(records, opts);
            summary = dataset_adaptor_utilities.download_record_suffix_dataset( ...
                data_dir, records, record_indices, base_files, ...
                record_suffixes, mirrors, build_url_func, opts, dataset_name);
        end

        function signal = extract_exact_range_static(signal, start_sample, end_sample, t0, Fs)
            % Extract exact sample range from resampled window (static helper)
            t_start = (start_sample - 1) / Fs;
            window_start_idx = round((t_start - t0) * Fs) + 1;
            window_start_idx = max(1, min(size(signal, 1), window_start_idx));
            L = end_sample - start_sample + 1;
            window_end_idx = min(size(signal, 1), window_start_idx + L - 1);
            signal = signal(window_start_idx:window_end_idx, :);
        end

        function result = execute_in_data_dir(data_dir, rec, func)
            % Execute a record-local function while handling nested record paths.

            rec_char = strrep(convertStringsToChars(rec), '\', '/');
            rec_parts = strsplit(rec_char, '/');
            rec_base = rec_parts{end};
            if numel(rec_parts) > 1
                rec_dir = fullfile(data_dir, rec_parts{1:end-1});
            else
                rec_dir = data_dir;
            end

            old_dir = pwd;
            try
                cd(rec_dir);
                result = func(rec_base);
                cd(old_dir);
            catch ME
                cd(old_dir);
                rethrow(ME);
            end
        end

        function all_exist = check_files_exist(data_dir, rec, extensions)
            % Verify required WFDB files are present
            % Returns true if all files exist, throws error otherwise

            rec_char = strrep(convertStringsToChars(rec), '\', '/');
            rec_parts = strsplit(rec_char, '/');
            rec_base = string(rec_parts{end});
            if numel(rec_parts) > 1
                rec_dir = fullfile(data_dir, rec_parts{1:end-1});
            else
                rec_dir = data_dir;
            end

            for ext = extensions
                file = fullfile(rec_dir, char(rec_base + ext));
                if ~isfile(file)
                    error('IECG_Dataset:NotDownloaded', ...
                        'Missing file "%s"; run download_dataset() first.', char(fullfile(rec_dir, char(rec_base + ext))));
                end
            end
            all_exist = true;
        end

        function Fs_scalar = validate_and_extract_uniform_fs(Fs_native, rec)
            % Ensure all channels have same sampling frequency

            if numel(Fs_native) > 1
                if ~all(Fs_native == Fs_native(1))
                    error('IECG_Dataset:MixedFs', ...
                        'Record "%s" has channels with different sampling rates.', char(rec));
                end
                Fs_scalar = Fs_native(1);
            else
                Fs_scalar = Fs_native;
            end
        end

        % ===== ANNOTATIONS =====

        function [an_start, an_end, an_code] = resample_and_filter_annotations(...
                an_start_native, an_code, Fs_native, Fs_target, ...
                start_sample, end_sample, M_target)
            % Convert annotations to target Fs and filter by range (relative to output)

            % Time-warp to target frequency
            an_t = (an_start_native - 1) / Fs_native;
            an_start_full = max(1, min(M_target, floor(an_t * Fs_target + 1)));
            an_end_full = an_start_full;  % Point events

            % Filter by overlap with requested range
            overlap_mask = (an_end_full >= start_sample) & (an_start_full <= end_sample);
            an_start = an_start_full(overlap_mask);
            an_end = an_end_full(overlap_mask);
            an_code = an_code(overlap_mask);

            % Convert to relative indices (1-based in extracted signal)
            an_start = an_start - start_sample + 1;
            an_end = an_end - start_sample + 1;

            % Clamp to valid range [1..L]
            L = end_sample - start_sample + 1;
            an_start = max(1, min(L, an_start));
            an_end = max(1, min(L, an_end));

            % Ensure column vectors
            an_start = an_start(:);
            an_end = an_end(:);
            an_code = an_code(:);
        end

        % ===== SIGNAL PROCESSING =====

        function signal = resample_signal_rational(sig, Fs_native, Fs_target, Nch)
            % Memory-efficient resampling using MATLAB's resample() function
            % Uses rational approximation (p/q) instead of time vectors
            % Memory savings: ~33% vs interp1 approach for large signals
            %
            % Inputs:
            %   sig        : M_native x Nch signal matrix
            %   Fs_native  : Native sampling frequency (Hz)
            %   Fs_target  : Target sampling frequency (Hz)
            %   Nch        : Number of channels
            % Outputs:
            %   signal     : M_target x Nch resampled signal
            sig = dataset_adaptor_utilities.fill_nonfinite_signal(sig);

            M_native = size(sig, 1);

            % Handle edge case: single sample
            if M_native == 1
                signal = repmat(sig, round(Fs_target/Fs_native), 1);
                return;
            end

            % Calculate rational approximation of frequency ratio
            [p, q] = rat(Fs_target / Fs_native, 1e-6);

            % Resample first channel to determine actual output length
            % (resample() may produce slightly different length than formula)
            sig_ch1 = resample(sig(:, 1), p, q);
            M_actual = length(sig_ch1);

            % Pre-allocate output with actual length
            signal = zeros(M_actual, Nch);
            signal(:, 1) = sig_ch1;

            % Resample remaining channels
            for c = 2:Nch
                signal(:, c) = resample(sig(:, c), p, q);
            end
            signal = dataset_adaptor_utilities.fill_nonfinite_signal(signal);
        end

        % ===== METADATA =====

        function metadata = get_record_metadata(data_dir, rec, Fs, Fs_native)
            % Get record metadata (length, resampled size)

            result = dataset_adaptor_utilities.execute_in_data_dir(data_dir, rec, ...
                @(rec_char) dataset_adaptor_utilities.load_record_length_metadata_wrapper(rec_char));
            Fs_native_header = result{1};
            M_native_full = result{2};

            if nargin < 4 || isempty(Fs_native)
                Fs_native = Fs_native_header;
            end
            Fs_native = dataset_adaptor_utilities.validate_and_extract_uniform_fs(Fs_native, rec);
            t_native_end = (M_native_full - 1) / Fs_native;
            M_target = round(t_native_end * Fs) + 1;

            metadata = struct(...
                'M_native_full', M_native_full, ...
                't_native_end', t_native_end, ...
                'M_target', M_target);
        end

        function cache_key = make_cache_key(rec, Fs)
            % Create cache key for metadata caching

            cache_key = sprintf('%s_%.1f', char(rec), Fs);
        end

        function metadata = get_or_cache_metadata(cache, data_dir, rec, Fs, Fs_native)
            % Get metadata with caching support (avoids redundant wfdbdesc calls)

            if isempty(cache)
                % No cache available - compute directly
                metadata = dataset_adaptor_utilities.get_record_metadata(...
                    data_dir, rec, Fs, Fs_native);
                return;
            end

            cache_key = dataset_adaptor_utilities.make_cache_key(rec, Fs);

            if cache.isKey(cache_key)
                % Cache hit
                metadata = cache(cache_key);
            else
                % Cache miss - compute and store
                metadata = dataset_adaptor_utilities.get_record_metadata(...
                    data_dir, rec, Fs, Fs_native);
                cache(cache_key) = metadata;
            end
        end

        % ===== VALIDATION =====

        function validate_sample_range(start_sample, end_sample, M_target, Fs)
            % Check sample range is valid

            if start_sample < 1 || start_sample > M_target
                error('IECG_Dataset:BadSampleRange', ...
                    'start_sample=%d is out of valid range [1..%d] (Fs=%.1f Hz).', ...
                    start_sample, M_target, Fs);
            end
            if end_sample < start_sample
                error('IECG_Dataset:BadSampleRange', ...
                    'end_sample=%d < start_sample=%d (Fs=%.1f Hz).', ...
                    end_sample, start_sample, Fs);
            end
        end

        function [t0, tf, idx_start_native, idx_end_native] = calculate_sample_window(...
                start_sample, end_sample, Fs, Fs_native, M_native_full, t_native_end)
            % Calculate native sample window with 10% buffer

            % Calculate time window with buffer
            t_start = (start_sample - 1) / Fs;
            t_end = (end_sample - 1) / Fs;
            t_duration = t_end - t_start;
            t_buffer = t_duration * dataset_adaptor_utilities.SAMPLE_WINDOW_BUFFER_PERCENT;
            t0 = max(0, t_start - t_buffer);
            tf = min(t_native_end, t_end + t_buffer);

            % Convert to native sample indices (0-based for WFDB)
            idx_start_native = floor(t0 * Fs_native);
            idx_end_native = ceil(tf * Fs_native);
            % Clamp to valid range
            idx_start_native = max(0, min(M_native_full - 1, idx_start_native));
            idx_end_native = max(0, min(M_native_full - 1, idx_end_native));
        end

        % ===== URL BUILDING =====

        function sig = load_signal_only(data_dir, rec, start_sample, end_sample, M_target, idx_start_native, idx_end_native)
            % Load a WFDB signal window without requiring an annotation file.

            result = dataset_adaptor_utilities.execute_in_data_dir(data_dir, rec, ...
                @(rec_char) load_signal_helper(rec_char, start_sample, end_sample, M_target, idx_start_native, idx_end_native));
            sig = result{1};

            function out = load_signal_helper(rec_char, start_samp, end_samp, total_samples, idx_start, idx_end)
                if start_samp == 1 && end_samp == total_samples
                    [sig_local, ~, ~] = dataset_adaptor_utilities.read_wfdb_signal(rec_char, [], [], []);
                else
                    [sig_local, ~, ~] = dataset_adaptor_utilities.read_wfdb_signal( ...
                        rec_char, [], idx_end + 1, idx_start + 1);
                end

                if isempty(sig_local)
                    error('IECG_Dataset:NotFound', ...
                        'Failed to read signal for record "%s".', rec_char);
                end

                out = {sig_local};
            end
        end

        function signal = resample_and_extract_signal(sig, ...
                start_sample, end_sample, Fs, Fs_native, M_target, ...
                t0, tf, Nch)
            % Resample windowed signal and extract exact range

            M_window_native = size(sig, 1);
            t_start = (start_sample - 1) / Fs;

            if start_sample == 1 && end_sample == M_target
                % Full record path
                t_window_native = (0:M_window_native-1)' / Fs_native;
                M_window_resampled = M_target;
                t_window_resampled = (0:M_window_resampled-1)' / Fs;
                window_start_idx = 1;
            else
                % Partial record path - resample window then extract exact range
                t_window_native = t0 + (0:M_window_native-1)' / Fs_native;
                M_window_resampled = round((tf - t0) * Fs) + 1;
                t_window_resampled = t0 + (0:M_window_resampled-1)' / Fs;
                % Calculate offset of requested range within resampled window
                window_start_idx = round((t_start - t0) * Fs) + 1;
                window_start_idx = max(1, min(M_window_resampled, window_start_idx));
            end

            % Per-channel resample
            signal_window = zeros(M_window_resampled, Nch);
            for c = 1:Nch
                v = sig(:, c);
                % Handle edge case: interp1 requires at least 2 points
                if numel(v) < 2 || numel(t_window_resampled) < 2
                    % For very small windows, just replicate the value(s)
                    if numel(v) == 1
                        signal_window(:, c) = repmat(v, M_window_resampled, 1);
                    else
                        % Shouldn't happen, but handle gracefully
                        signal_window(:, c) = v(1);
                    end
                else
                    signal_window(:, c) = interp1(t_window_native, v, ...
                        t_window_resampled, 'spline', 'extrap');
                end
            end

            % Extract exact requested range from resampled window
            if start_sample == 1 && end_sample == M_target
                signal = signal_window;
            else
                L = end_sample - start_sample + 1;
                window_end_idx = window_start_idx + L - 1;
                window_end_idx = min(M_window_resampled, window_end_idx);
                signal = signal_window(window_start_idx:window_end_idx, :);
            end
        end

        % ===== SIGNAL METADATA =====

        function names = get_signal_names(siginfo)
            % Extract signal names from siginfo (fallback to 'CH1', 'CH2', etc.)

            names = cell(1, length(siginfo));
            for i = 1:length(siginfo)
                if isfield(siginfo(i), 'Description') && ~isempty(siginfo(i).Description)
                    names{i} = siginfo(i).Description;
                else
                    names{i} = sprintf('CH%d', i);
                end
            end
        end

        function [wfdb_siginfo, Fs_native, actual_nsig] = load_siginfo_with_channel_count(rec_char)
            % Load siginfo and determine actual channel count with a tiny read.

            [wfdb_siginfo, Fs_native] = dataset_adaptor_utilities.parse_wfdb_header_metadata(rec_char);
            [sig, ~, ~] = dataset_adaptor_utilities.read_wfdb_signal(rec_char, [], 2, []);
            if isempty(sig)
                error('IECG_Dataset:NotFound', ...
                    'Failed to read signal for record "%s".', rec_char);
            end
            actual_nsig = size(sig, 2);
        end

        function siginfo = build_complete_siginfo(wfdb_siginfo, actual_nsig, Fs_native, rec)
            % Build complete siginfo structure from WFDB metadata

            signal_names = dataset_adaptor_utilities.get_signal_names(wfdb_siginfo);
            if numel(wfdb_siginfo) < actual_nsig
                % Fallback names if metadata incomplete
                signal_names = arrayfun(@(i) sprintf('Ch%d', i), 1:actual_nsig, 'UniformOutput', false);
            else
                signal_names = signal_names(1:actual_nsig);
            end

            % Build base structure
            siginfo = repmat(struct('Gain', 1, 'Description', '', 'Units', 'mV', ...
                'NativeFs', Fs_native, 'RecordName', char(rec)), actual_nsig, 1);

            % Fill in details
            for c = 1:actual_nsig
                siginfo(c).Description = signal_names{c};
                if numel(wfdb_siginfo) >= c && isfield(wfdb_siginfo(c), 'Gain')
                    % Parse gain from WFDB's Gain field (format: "200" or "200.0")
                    gain_str = wfdb_siginfo(c).Gain;
                    gain_val = str2double(gain_str);
                    if ~isnan(gain_val)
                        siginfo(c).Gain = gain_val;
                    end
                end
            end
        end

        % ===== ANNOTATION CODES =====
        function [Fs_native, M_native] = load_record_length_metadata(rec_char)
            % Load record length from metadata only (no signal data loaded)

            [siginfo, Fs_native] = dataset_adaptor_utilities.parse_wfdb_header_metadata(rec_char);
            if isempty(siginfo)
                error('IECG_Dataset:NotFound', ...
                    'No signal information found for record "%s".', rec_char);
            end
            M_native = siginfo(1).LengthSamples;
        end

        % ===== DOWNLOAD =====

        function opts = set_download_defaults(opts)
            % Apply default values for download options

            if nargin < 1 || isempty(opts)
                opts = struct();
            end
            if ~isfield(opts, 'timeout_s')
                opts.timeout_s = dataset_adaptor_utilities.DEFAULT_DOWNLOAD_TIMEOUT_S;
            end
            if ~isfield(opts, 'max_retries')
                opts.max_retries = dataset_adaptor_utilities.DEFAULT_MAX_RETRIES;
            end
            if ~isfield(opts, 'user_agent')
                opts.user_agent = dataset_adaptor_utilities.DEFAULT_USER_AGENT;
            end
            if ~isfield(opts, 'mode'), opts.mode = 'all'; end
            if ~isfield(opts, 'record_indices'), opts.record_indices = []; end
        end

        function params = parse_get_record_data_inputs(varargin)
            % Parse optional inputs for get_record_data()

            p = inputParser;
            addOptional(p, 'start_sample', 1, @(x) isscalar(x) && isnumeric(x) && x >= 1);
            addOptional(p, 'end_sample', [], @(x) isempty(x) || (isscalar(x) && isnumeric(x)));
            addOptional(p, 'siginfo', [], @(x) isempty(x) || isstruct(x));
            parse(p, varargin{:});

            params.start_sample = p.Results.start_sample;
            params.end_sample = p.Results.end_sample;
            params.siginfo = p.Results.siginfo;
        end

        function siginfo = validate_or_load_siginfo(siginfo, rec, load_func)
            % Validate provided siginfo or load it

            if isempty(siginfo)
                siginfo = load_func();
            else
                if ~isfield(siginfo, 'RecordName') || ~strcmp(siginfo(1).RecordName, char(rec))
                    error('IECG_Dataset:BadSiginfo', ...
                        'Provided siginfo RecordName does not match record "%s".', char(rec));
                end
            end
        end

        % ===== HIGH-LEVEL LOADERS =====

        function signal_names = load_signal_names(data_dir, rec)
            % Load signal names for a record

            wfdb_siginfo = dataset_adaptor_utilities.execute_in_data_dir(data_dir, rec, ...
                @(rec_char) dataset_adaptor_utilities.parse_wfdb_header_metadata(rec_char));

            signal_names = string(dataset_adaptor_utilities.get_signal_names(wfdb_siginfo));
        end

        function samples_number = load_samples_count(data_dir, rec, Fs)
            % Get number of samples after resampling (uses metadata only)

            metadata = dataset_adaptor_utilities.execute_in_data_dir(data_dir, rec, ...
                @(rec_char) dataset_adaptor_utilities.load_record_length_metadata_wrapper(rec_char));
            Fs_native = metadata{1};
            M_native = metadata{2};

            % Validate uniform Fs (defensive, typically uniform for MIT-BIH datasets)
            Fs_native = dataset_adaptor_utilities.validate_and_extract_uniform_fs(Fs_native, rec);

            % Calculate resampled length
            t_native = (0:M_native-1)' / Fs_native;
            samples_number = round(t_native(end) * Fs) + 1;
        end

        function siginfo = load_siginfo(data_dir, rec)
            % Load complete signal metadata for a record

            result = dataset_adaptor_utilities.execute_in_data_dir(data_dir, rec, ...
                @(rec_char) dataset_adaptor_utilities.load_siginfo_with_channel_count_wrapper(rec_char));
            wfdb_siginfo = result{1};
            Fs_native = result{2};
            actual_nsig = result{3};

            % Validate uniform Fs (defensive, typically uniform for MIT-BIH datasets)
            Fs_native = dataset_adaptor_utilities.validate_and_extract_uniform_fs(Fs_native, rec);

            siginfo = dataset_adaptor_utilities.build_complete_siginfo(...
                wfdb_siginfo, actual_nsig, Fs_native, rec);
        end

        function [siginfo, Fs_native] = parse_wfdb_header_metadata(rec_char)
            % Parse WFDB header metadata directly from the local .hea file.

            header_path = [rec_char '.hea'];
            fid = fopen(header_path, 'r');
            if fid == -1
                error('IECG_Dataset:NotFound', ...
                    'Header file not found for record "%s".', rec_char);
            end
            cleanup = onCleanup(@() fclose(fid)); %#ok<NASGU>

            first_line = fgetl(fid);
            if ~ischar(first_line)
                error('IECG_Dataset:NotFound', ...
                    'Header file is empty for record "%s".', rec_char);
            end

            first_tokens = strsplit(strtrim(first_line));
            if numel(first_tokens) < 4
                error('IECG_Dataset:BadHeader', ...
                    'Header line is malformed for record "%s".', rec_char);
            end

            channel_count = str2double(first_tokens{2});
            Fs_native = str2double(first_tokens{3});
            sample_count = str2double(first_tokens{4});
            if isnan(channel_count) || isnan(Fs_native) || isnan(sample_count)
                error('IECG_Dataset:BadHeader', ...
                    'Header metadata is invalid for record "%s".', rec_char);
            end

            siginfo = repmat(struct( ...
                'Description', '', ...
                'SamplingFrequency', Fs_native, ...
                'Units', 'mV', ...
                'Gain', '1', ...
                'LengthSamples', sample_count), 1, channel_count);

            for channel_idx = 1:channel_count
                signal_line = fgetl(fid);
                while ischar(signal_line) && isempty(strtrim(signal_line))
                    signal_line = fgetl(fid);
                end
                if ~ischar(signal_line)
                    error('IECG_Dataset:BadHeader', ...
                        'Header ended early for record "%s".', rec_char);
                end

                signal_tokens = strsplit(strtrim(signal_line));
                if numel(signal_tokens) < 2
                    error('IECG_Dataset:BadHeader', ...
                        'Signal header line is malformed for record "%s".', rec_char);
                end

                gain_token = '1';
                if numel(signal_tokens) >= 3 && ~isempty(signal_tokens{3})
                    gain_token = signal_tokens{3};
                end
                units = 'mV';
                gain_parts = strsplit(gain_token, '/');
                gain_value = gain_parts{1};
                if numel(gain_parts) >= 2 && ~isempty(gain_parts{2})
                    units = gain_parts{2};
                end

                description = sprintf('Ch%d', channel_idx);
                if numel(signal_tokens) >= 9
                    description = strjoin(signal_tokens(9:end), ' ');
                elseif numel(signal_tokens) >= 2
                    description = signal_tokens{end};
                end

                siginfo(channel_idx).Description = description;
                siginfo(channel_idx).SamplingFrequency = Fs_native;
                siginfo(channel_idx).Units = units;
                siginfo(channel_idx).Gain = gain_value;
                siginfo(channel_idx).LengthSamples = sample_count;
            end
        end

        function record_indices = resolve_download_record_indices(records, opts)
            % Resolve which records should be downloaded for a dataset request.

            if nargin < 2, opts = struct(); end
            if ~isfield(opts, 'mode') || strcmpi(opts.mode, 'all')
                record_indices = 1:numel(records);
            else
                if ~isfield(opts, 'record_indices') || isempty(opts.record_indices)
                    error('IECG_Dataset:BadDownloadSpec', ...
                        'opts.record_indices is required when opts.mode=''records''.');
                end
                record_indices = opts.record_indices(:)';
            end
        end
    end
end
