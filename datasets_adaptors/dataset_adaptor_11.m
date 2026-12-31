classdef dataset_adaptor_11 < IECG_Dataset
    % dataset_adaptor_11 - VTaC ventricular tachycardia alarm dataset adaptor
    % Conforms to IECG_Dataset specification version 1.5 (2026-01-14)
    %
    % DATASET CHARACTERISTICS:
    %   Name: VTaC: A Benchmark Dataset of Ventricular Tachycardia Alarms from ICU Monitors
    %   Dataset ID: 11
    %   Records: 5037 annotated VT alarm events
    %   Duration: 6 minutes per record (5 min pre-alarm, 1 min post-alarm)
    %   Sampling rate: 250 Hz native
    %   Channels: ECG leads plus optional pulsatile signals
    %   Annotations: No WFDB beat annotations; adaptor exposes one conservative
    %                alarm-event annotation at the documented 5-minute alarm onset
    %   Version: 1.0
    %   Download mode: Manual (requires explicit download_dataset() call)

    properties (Constant, Access = private)
        DATASET_ID = 11;
        NATIVE_SAMPLING_RATE = 250;
        ALARM_ONSET_SEC = 300;
        RATIONAL_RESAMPLING_THRESHOLD = 100000;
        METADATA_RECORDS_FILE = "dataset_11_records.txt";
        METADATA_LABELS_FILE = "dataset_11_event_labels.csv";
        EXTRA_DOWNLOAD_FILES = ["LICENSE.txt"; "RECORDS"; "event_labels.csv"; "benchmark_data_split.csv"];
    end

    properties (Access = private)
        datasets_dir (1,1) string
        vtac_version (1,1) string
        mirrors (1,:) string
        records (:,1) string
        label_map
        metadata_cache
    end

    methods
        function obj = dataset_adaptor_11(datasets_dir, varargin)
            arguments
                datasets_dir (1,1) string
            end
            arguments (Repeating)
                varargin
            end
            obj.datasets_dir = datasets_dir;
            obj.vtac_version = "1.0";
            obj.mirrors = "https://physionet.org/files/vtac/1.0";
            obj.records = obj.load_records_manifest();
            obj.label_map = obj.load_label_map();
            obj.metadata_cache = containers.Map('KeyType', 'char', 'ValueType', 'any');
        end
    end

    methods
        function summary = download_dataset(obj, opts)
            if nargin < 2, opts = struct(); end
            summary = dataset_adaptor_utilities.download_record_suffix_adaptor( ...
                obj.get_data_dir(), obj.get_dataset_name(), opts, obj.records, obj.EXTRA_DOWNLOAD_FILES, [".dat"; ".hea"], ...
                obj.mirrors, @(base, rel_file) obj.build_dataset_url(base, rel_file));
        end

        function name = get_dataset_name(obj) %#ok<MANU>
            name = "VTaC: A Benchmark Dataset of Ventricular Tachycardia Alarms from ICU Monitors";
        end

        function r_count = get_records_count(obj)
            r_count = numel(obj.records);
        end

        function codes = get_annotation_codes_map(obj) %#ok<MANU>
            code = ["VT_FALSE"; "VT_TRUE"];
            short_desc = ["False VT alarm"; "True VT alarm"];
            full_desc = [ ...
                "Conservative alarm event annotation at the documented 5-minute VT alarm onset with final label False"; ...
                "Conservative alarm event annotation at the documented 5-minute VT alarm onset with final label True"];
            codes = table(code, short_desc, full_desc, ...
                'VariableNames', {'code', 'short_desc', 'full_desc'});
        end

        function rec_name = get_record_name(obj, r_idx)
            rec_name = obj.records(r_idx);
        end

        function signal_names = get_signal_names(obj, r_idx)
            signal_names = dataset_adaptor_utilities.load_signal_names( ...
                obj.get_data_dir(), obj.records(r_idx));
        end

        function samples_number = get_record_samples_count(obj, r_idx, Fs)
            samples_number = dataset_adaptor_utilities.load_samples_count( ...
                obj.get_data_dir(), obj.records(r_idx), Fs);
        end

        function siginfo = get_record_siginfo(obj, r_idx)
            siginfo = dataset_adaptor_utilities.load_siginfo( ...
                obj.get_data_dir(), obj.records(r_idx));
        end

        function [signal, siginfo, an_start, an_end, an_code] = get_record_data(obj, r_idx, Fs, varargin)
            params = dataset_adaptor_utilities.parse_get_record_data_inputs(varargin{:});
            start_sample = params.start_sample;
            end_sample = params.end_sample;
            siginfo = params.siginfo;

            rec = obj.get_record_name(r_idx);
            data_dir = obj.get_data_dir();
            dataset_adaptor_utilities.check_files_exist(data_dir, rec, [".dat", ".hea"]);

            siginfo = dataset_adaptor_utilities.validate_or_load_siginfo( ...
                siginfo, rec, @() obj.get_record_siginfo(r_idx));
            Fs_native = siginfo(1).NativeFs;
            Nch = numel(siginfo);

            metadata = dataset_adaptor_utilities.get_or_cache_metadata( ...
                obj.metadata_cache, data_dir, rec, Fs, Fs_native);
            M_target = metadata.M_target;

            if isempty(end_sample)
                end_sample = M_target;
            end
            end_sample = min(end_sample, M_target);

            [t0, tf, idx_start_native, idx_end_native] = ...
                dataset_adaptor_utilities.calculate_sample_window( ...
                    start_sample, end_sample, Fs, Fs_native, ...
                    metadata.M_native_full, metadata.t_native_end);

            sig = dataset_adaptor_utilities.load_signal_only( ...
                data_dir, rec, start_sample, end_sample, M_target, ...
                idx_start_native, idx_end_native);

            M_window_native = size(sig, 1);
            is_full_record = (start_sample == 1 && end_sample == M_target);
            use_rational = (M_window_native > obj.RATIONAL_RESAMPLING_THRESHOLD) || is_full_record;

            if use_rational
                signal = dataset_adaptor_utilities.resample_signal_rational(sig, Fs_native, Fs, Nch);
                if ~is_full_record
                    signal = dataset_adaptor_utilities.extract_exact_range_static( ...
                        signal, start_sample, end_sample, t0, Fs);
                end
            else
                signal = dataset_adaptor_utilities.resample_and_extract_signal( ...
                    sig, start_sample, end_sample, Fs, Fs_native, M_target, t0, tf, Nch);
            end

            an_start_native = obj.get_alarm_onset_sample_native(Fs_native);
            an_code_native = string(obj.label_map(char(rec)));
            [an_start, an_end, an_code] = dataset_adaptor_utilities.resample_and_filter_annotations( ...
                an_start_native, an_code_native, Fs_native, Fs, start_sample, end_sample, M_target);
        end
    end

    methods (Access = protected)
        function data_dir = get_data_dir(obj)
            data_dir = fullfile(char(obj.datasets_dir), '11', 'data');
        end
    end

    methods (Access = private)
        function records = load_records_manifest(obj)
            manifest_path = obj.get_metadata_path(obj.METADATA_RECORDS_FILE);
            records = readlines(manifest_path);
            records = strtrim(records);
            records = records(strlength(records) > 0);
        end

        function label_map = load_label_map(obj)
            labels_path = obj.get_metadata_path(obj.METADATA_LABELS_FILE);
            labels_tbl = readtable(labels_path, 'TextType', 'string');
            label_map = containers.Map('KeyType', 'char', 'ValueType', 'char');
            for row_idx = 1:height(labels_tbl)
                key = "waveforms/" + labels_tbl.record(row_idx) + "/" + labels_tbl.event(row_idx);
                decision = upper(strtrim(labels_tbl.decision(row_idx)));
                label_map(char(key)) = char("VT_" + decision);
            end
        end

        function metadata_path = get_metadata_path(obj, file_name)
            metadata_path = fullfile(obj.datasets_dir, string(obj.DATASET_ID), 'metadata', file_name);
        end

        function onset_sample = get_alarm_onset_sample_native(obj, Fs_native) %#ok<MANU>
            onset_sample = round(obj.ALARM_ONSET_SEC * Fs_native) + 1;
        end

        function url = build_dataset_url(~, base, rel_file)
            rel_file = strrep(char(rel_file), '\', '/');
            base = regexprep(char(base), '/+$', '');
            url = sprintf('%s/%s', base, rel_file);
        end
    end
end
