function rows = run_peat(id, selection, options)
% Run local records with one Max and one P95 detector. See README.md.
% Data contract: specs/core/input_spec.md
arguments
    id (1,1) double {mustBeMember(id,[11 12])}
    selection
    options.classifier (1,1) string {mustBeMember(options.classifier,["FA","ML","OR"])} = "OR"
    options.sdr (1,2) double {mustBeInteger,mustBePositive,mustBeFinite} = [512 2048]
    options.thresholds (1,2) double {mustBeInRange(options.thresholds,0,1)} = [.75 .50]
    options.mkn (1,3) double {mustBeInteger,mustBePositive,mustBeFinite} = [4 2 4]
    options.htm (1,1) struct = struct()
    options.download (1,1) logical = true
    options.saveDetails (1,1) logical = false
    options.parallel (1,1) logical = false
    options.output (1,1) string = "results"
    options.firstTwo (1,1) logical = false
    options.faWindow (1,1) double {mustBeMember(options.faWindow,[10 14])} = 10
end
setup_peat();
if options.parallel
    pool = gcp('nocreate');
    if isempty(pool)
        parpool('Processes');
    else
        assert(isa(pool,'parallel.ProcessPool') && isa(pool.Cluster,'parallel.cluster.Local'), ...
            'PEAT:Pool','Use a local Processes pool for independent per-record working directories.');
    end
end

cfg = htm_config('canonical_normalize',options.htm);
assert(strcmp(cfg.variant,'sample_stream') && strcmp(cfg.sample_stream.scoring.source,'raw_anomaly'), ...
    'PEAT:Config','Use sample_stream with raw_anomaly.');
for j=1:2
    cfg.sample_stream.encoder.sdr_size = options.sdr(j);
    cfg.output.return_lead_data_array = options.saveDetails;
    cfg.output.verbose = false;
    configs(j) = htm_config('canonical_validate',cfg); %#ok<AGROW>
end
[records,ds] = prepare_data(id,selection,download=options.download);
assert(numel(unique(records.idx))==height(records),'PEAT:Selection','Remove duplicate indices.');
if ~isfolder(options.output), mkdir(options.output); end
[~,tag] = fileparts(tempname(options.output));
folder = fullfile(options.output,"ds"+id+"_"+tag);
mkdir(folder);
save(fullfile(folder,'settings.mat'),'options','configs','records');
n = height(records);
results = cell(n,1);
if options.parallel
    parfor j=1:n
        results{j} = simulate(ds,id,records(j,:),options,configs,folder);
    end
else
    for j=1:n
        results{j} = simulate(ds,id,records(j,:),options,configs,folder);
    end
end
rows = vertcat(results{:});
file = fullfile(folder,'records.csv');
writetable(rows,file);
fprintf('Saved %s\n',file);
end

function r = simulate(ds,id,r,opt,configs,folder)
timer = tic;
original = rng;
restore = onCleanup(@() rng(original));
rng(12345,'twister');
[x,info,~,~,label] = ds.get_record_data(r.idx,125);
assert(~isempty(x) && size(x,2)==numel(info) && size(x,1)>=300*125 && ...
    endsWith(string(label),"_TRUE")==r.truth,'PEAT:Record','Check waveform and label for record %d.',r.idx);
in.signal = x;
in.siginfo = info;
in.Fs = 125;
in.record_name = char(r.fileName);
in.record_idx = r.idx;
in.dataset_id = id;
in.window_start_sample = 1;
in.record_decision_context = struct('alarm_type','VENTRICULAR_TACHYCARDIA', ...
    'alarm_onset_sec',300,'fa_window_sec',opt.faWindow,'is_true_alarm',r.truth,'record_id',char(r.fileName), ...
    'record_name',in.record_name,'record_idx',r.idx,'dataset_id',id,'cinc2015_mode','real_time');
fa = cinc2015_fuzzy_algebra_record_process(in);
ml = cinc2015_logic_ml_record_process(in);
decision = fa.cinc2015_record_decision;
other = ml.cinc2015_record_decision;
assert(strcmp(decision.status,'ok'),'PEAT:FA','Record %d FA failed. %s',r.idx,decision.failure_reason);
assert(strcmp(other.status,'ok'),'PEAT:ML','Record %d ML failed. %s',r.idx,other.failure_reason);
r.FA = decision.predicted_true_alarm;
r.ML = other.predicted_true_alarm;
r.ML_note = string(other.failure_reason);
r.OR = r.FA | r.ML;
r.classifier = opt.classifier;
r.F0 = r.(opt.classifier);
in.policy_cfg = htm_config('policy_defaults');
in.record_runtime.training_beats = 180;
leads = find(ismember(upper(string({info.Description})),get_ecg_lead_names()));
if opt.firstTwo && numel(leads)>2
    leads = leads(1:2);
    in.signal = x(:,leads);
    in.siginfo = info(leads);
end
r.leadCount = numel(leads);
assert(r.leadCount==1 || opt.mkn(2)<=r.leadCount,'PEAT:Leads','K exceeds the available leads.');
r.maxSDR = opt.sdr(1);
r.p95SDR = opt.sdr(2);
% Evidence always covers the last ten seconds, including in the 14 s FA experiment.
window = [290 300];
evidenceTiming.window_metadata.model_window_sec = window;
reducers = {'max','p95'};
for k=1:2
    if k==1 || opt.sdr(1)~=opt.sdr(2)
        in.record_runtime.htm = configs(k);
        out = htm_ecg_record_process(in);
        d.generic_detector_result = out.normalized_detector_result;
        d.record_window_summary.total_samples_full = size(x,1);
    end
    streams(k) = peat_evidence(d,evidenceTiming,reducers{k},opt.thresholds(k),opt.mkn); %#ok<AGROW>
end
r.M = streams(1).presence;
r.P = streams(2).presence;
for name = ["FA","ML","OR"]
    r.("LVL_"+name) = peat_level(r.(name),r.M,r.P);
end
r.level = r.("LVL_"+opt.classifier);
r.detail = "";
if opt.saveDetails
    wave.Fs_save = in.Fs;
    wave.lead_names = d.generic_detector_result.lead_names;
    wave.raw_waveform = x(:,leads);
    wave.filtered_waveform = reshape([out.lead_data_array.filtered_signal],[],numel(leads));
    labels = ["M" "P"]+opt.sdr;
    identity = sprintf('Dataset %d   /   Record %d   /   %s',id,r.idx,r.fileName);
    r.detail = fullfile(folder,"ds"+id+"_record"+r.idx+".mat");
    save(r.detail,'streams','wave','labels','identity','window','decision','other');
end
r.seconds = toc(timer);
fprintf('DS%d #%d %s FA=%d ML=%d M%d=%d P%d=%d LVL%d (%.1f s)\n', ...
    id,r.idx,r.fileName,r.FA,r.ML,r.maxSDR,r.M,r.p95SDR,r.P,r.level,r.seconds);
end
