classdef dataset_adaptor_12 < IECG_Dataset
    % dataset_adaptor_12 - PhysioNet/CinC 2015 false alarm dataset adaptor
    % Conforms to IECG_Dataset specification version 1.5 (2026-01-14)
    %
    % DATASET CHARACTERISTICS:
    %   Name: PhysioNet/Computing in Cardiology Challenge 2015 False Alarm Database
    %   Dataset ID: 12
    %   Records: 750 public training alarms
    %   Duration: 5 minutes ("real-time") or 5.5 minutes ("retrospective")
    %   Sampling rate: 250 Hz native
    %   Channels: Two ECG leads and one or more pulsatile signals
    %   Annotations: No WFDB beat annotations; adaptor exposes one conservative
    %                alarm-event annotation at the documented 5-minute alarm onset
    %   Version: 1.0.0
    %   Download mode: Manual (requires explicit download_dataset() call)

    properties (Constant, Access = private)
        DATASET_ID = 12;
        NATIVE_SAMPLING_RATE = 250;
        ALARM_ONSET_SEC = 300;
        METADATA_RECORDS_FILE = "dataset_12_records.txt";
        METADATA_ALARMS_FILE = "dataset_12_alarms.txt";
        EXTRA_DOWNLOAD_FILES = ["training/ALARMS"; "training/RECORDS"; "LICENSE.txt"];
    end

    properties (Access = private)
        datasets_dir (1,1) string
        challenge_version (1,1) string
        mirrors (1,:) string
        records (:,1) string
        alarm_code_map
        metadata_cache
    end

    methods
        function obj = dataset_adaptor_12(datasets_dir, varargin)
            arguments
                datasets_dir (1,1) string
            end
            arguments (Repeating)
                varargin
            end
            obj.datasets_dir = datasets_dir;
            obj.challenge_version = "1.0.0";
            obj.mirrors = "https://physionet.org/files/challenge-2015/1.0.0";
            obj.records = obj.load_records_manifest();
            obj.alarm_code_map = obj.load_alarm_map();
            obj.metadata_cache = containers.Map('KeyType', 'char', 'ValueType', 'any');
        end
    end

    methods
        function summary = download_dataset(obj, opts)
            if nargin < 2, opts = struct(); end
            summary = dataset_adaptor_utilities.download_record_suffix_adaptor( ...
                obj.get_data_dir(), obj.get_dataset_name(), opts, obj.records, obj.EXTRA_DOWNLOAD_FILES, [".hea"; ".mat"], ...
                obj.mirrors, @(base, rel_file) obj.build_dataset_url(base, rel_file));
        end

        function name = get_dataset_name(obj) %#ok<MANU>
            name = "PhysioNet/Computing in Cardiology Challenge 2015 False Alarm Database";
        end

        function r_count = get_records_count(obj)
            r_count = numel(obj.records);
        end

        function codes = get_annotation_codes_map(obj) %#ok<MANU>
            alarm_types = ["ASYSTOLE", "BRADYCARDIA", "TACHYCARDIA", ...
                "VENTRICULAR_TACHYCARDIA", "VENTRICULAR_FLUTTER_FIB"];
            decisions = ["FALSE", "TRUE"];
            code = strings(0, 1);
            short_desc = strings(0, 1);
            full_desc = strings(0, 1);
            for type_idx = 1:numel(alarm_types)
                for decision_idx = 1:numel(decisions)
                    code(end+1, 1) = alarm_types(type_idx) + "_" + decisions(decision_idx); %#ok<AGROW>
                    short_desc(end+1, 1) = replace(lower(alarm_types(type_idx)), "_", " ") + " " + lower(decisions(decision_idx)); %#ok<AGROW>
                    full_desc(end+1, 1) = decisions(decision_idx) + " " + replace(alarm_types(type_idx), "_", " ") + " alarm at the documented 5-minute alarm onset"; %#ok<AGROW>
                end
            end
            codes = table(code, short_desc, full_desc, ...
                'VariableNames', {'code', 'short_desc', 'full_desc'});
        end

        function rec_name = get_record_name(obj, r_idx)
            rec_name = obj.records(r_idx);
        end

        function signal_names = get_signal_names(obj, r_idx)
            signal_names = string({obj.get_record_siginfo(r_idx).Description})';
        end

        function samples_number = get_record_samples_count(obj, r_idx, Fs)
            samples_number = dataset_adaptor_utilities.load_samples_count( ...
                obj.get_data_dir(), obj.records(r_idx), Fs);
        end

        function siginfo = get_record_siginfo(obj, r_idx)
            rec = obj.get_record_name(r_idx);
            siginfo = dataset_adaptor_utilities.execute_in_data_dir(obj.get_data_dir(), rec, ...
                @(rec_char) obj.read_siginfo_from_header(rec_char, rec));
        end

        function [signal, siginfo, an_start, an_end, an_code] = get_record_data(obj, r_idx, Fs, varargin)
            params = dataset_adaptor_utilities.parse_get_record_data_inputs(varargin{:});
            start_sample = params.start_sample;
            end_sample = params.end_sample;
            siginfo = params.siginfo;

            rec = obj.get_record_name(r_idx);
            data_dir = obj.get_data_dir();
            dataset_adaptor_utilities.check_files_exist(data_dir, rec, [".hea", ".mat"]);

            siginfo = dataset_adaptor_utilities.validate_or_load_siginfo( ...
                siginfo, rec, @() obj.get_record_siginfo(r_idx));
            Fs_native = siginfo(1).NativeFs;

            metadata = dataset_adaptor_utilities.get_or_cache_metadata( ...
                obj.metadata_cache, data_dir, rec, Fs, Fs_native);
            M_target = metadata.M_target;

            if isempty(end_sample)
                end_sample = M_target;
            end
            end_sample = min(end_sample, M_target);

            signal_native = dataset_adaptor_utilities.execute_in_data_dir(data_dir, rec, ...
                @(rec_char) obj.load_native_signal(rec_char));
            Nch = size(signal_native, 2);
            signal = dataset_adaptor_utilities.resample_signal_rational(signal_native, Fs_native, Fs, Nch);
            signal = obj.align_signal_length(signal, M_target);
            signal = signal(start_sample:end_sample, :);

            an_start_native = round(obj.ALARM_ONSET_SEC * Fs_native) + 1;
            an_code_native = string(obj.alarm_code_map(char(rec)));
            [an_start, an_end, an_code] = dataset_adaptor_utilities.resample_and_filter_annotations( ...
                an_start_native, an_code_native, Fs_native, Fs, start_sample, end_sample, M_target);
        end
    end

    methods (Access = protected)
        function data_dir = get_data_dir(obj)
            data_dir = fullfile(char(obj.datasets_dir), '12', 'data');
        end
    end

    methods (Access = private)
        function records = load_records_manifest(obj)
            manifest_path = obj.get_metadata_path(obj.METADATA_RECORDS_FILE);
            records = readlines(manifest_path);
            records = strtrim(records);
            records = records(strlength(records) > 0);
            records = "training/" + records;
        end

        function alarm_map = load_alarm_map(obj)
            alarms_path = obj.get_metadata_path(obj.METADATA_ALARMS_FILE);
            alarms_tbl = readtable(alarms_path, 'Delimiter', ',', ...
                'ReadVariableNames', false, 'TextType', 'string');
            alarms_tbl.Properties.VariableNames = {'record', 'alarm_type', 'is_true'};

            alarm_map = containers.Map('KeyType', 'char', 'ValueType', 'char');
            for row_idx = 1:height(alarms_tbl)
                record_key = "training/" + strtrim(alarms_tbl.record(row_idx));
                alarm_type = upper(strtrim(alarms_tbl.alarm_type(row_idx)));
                is_true_value = strtrim(string(alarms_tbl.is_true(row_idx)));
                if is_true_value == "1"
                    decision = "TRUE";
                else
                    decision = "FALSE";
                end
                alarm_map(char(record_key)) = char(alarm_type + "_" + decision);
            end
        end

        function siginfo = read_siginfo_from_header(~, rec_char, rec_name)
            [header_siginfo, Fs_native] = dataset_adaptor_utilities.parse_wfdb_header_metadata(rec_char);
            Nch = numel(header_siginfo);
            siginfo = repmat(struct( ...
                'Gain', 1, ...
                'Description', '', ...
                'Units', 'mV', ...
                'NativeFs', Fs_native, ...
                'RecordName', char(rec_name)), Nch, 1);

            for channel_idx = 1:Nch
                gain_val = str2double(string(header_siginfo(channel_idx).Gain));
                if isnan(gain_val)
                    gain_val = 1;
                end
                siginfo(channel_idx).Gain = gain_val;
                siginfo(channel_idx).Description = char(header_siginfo(channel_idx).Description);
                siginfo(channel_idx).Units = char(header_siginfo(channel_idx).Units);
                siginfo(channel_idx).NativeFs = Fs_native;
                siginfo(channel_idx).RecordName = char(rec_name);
            end
        end

        function signal_native = load_native_signal(~, rec_char)
            raw = load([rec_char '.mat'],'val');
            signal_native = double(raw.val)';
            signal_native(signal_native==-32768) = NaN;
            info = dataset_adaptor_utilities.parse_wfdb_header_metadata(rec_char);
            header = readlines([rec_char '.hea']);
            for k=1:numel(info)
                parts = split(strip(header(k+1)));
                pair = sscanf(char(info(k).Gain),'%f(%f)');
                baseline = str2double(parts(5));
                if numel(pair)>1, baseline=pair(2); end
                gain = pair(1);
                if gain==0, gain=200; end
                signal_native(:,k) = (signal_native(:,k)-baseline)/gain;
            end
        end

        function signal = align_signal_length(~, signal, target_length)
            current_length = size(signal, 1);
            if current_length > target_length
                signal = signal(1:target_length, :);
            elseif current_length < target_length
                signal = [signal; repmat(signal(end, :), target_length - current_length, 1)];
            end
        end

        function metadata_path = get_metadata_path(obj, file_name)
            metadata_path = fullfile(obj.datasets_dir, string(obj.DATASET_ID), 'metadata', file_name);
        end

        function url = build_dataset_url(~, base, rel_file)
            rel_file = strrep(char(rel_file), '\', '/');
            base = regexprep(char(base), '/+$', '');
            url = sprintf('%s/%s', base, rel_file);
        end
    end
end
