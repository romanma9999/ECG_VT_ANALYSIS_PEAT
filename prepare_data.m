function [records,ds] = prepare_data(id, selection, options)
% Prepare official PhysioNet metadata and fetch only missing waveform files.
% IDs are one-based positions in the original RECORDS file, before exclusions.
arguments
    id (1,1) double {mustBeMember(id,[11 12])}
    selection = "all"
    options.download (1,1) logical = true
    options.includeExcluded (1,1) logical = false
end
root = setup_path();
folder = fullfile(root,'datasets',string(id));
data = fullfile(folder,'data');
meta = fullfile(folder,'metadata');
if ~isfolder(meta), mkdir(meta); end
if id==12
    url = "https://physionet.org/files/challenge-2015/1.0.0/";
    paths = ["training/RECORDS","training/ALARMS"];
    names = ["records.txt","alarms.txt"];
    n = 750;
else
    url = "https://physionet.org/files/vtac/1.0/";
    paths = ["RECORDS","event_labels.csv","benchmark_data_split.csv"];
    names = ["records.txt","event_labels.csv","benchmark_data_split.csv"];
    n = 5037;
end
for j=1:numel(paths)
    file = fullfile(data,paths(j));
    if ~isfile(file)
        assert(options.download,'PEAT:Missing','Provide %s or enable downloads.',file);
        if ~isfolder(fileparts(file)), mkdir(fileparts(file)); end
        websave(file,url+paths(j),weboptions('Timeout',90));
    end
    copyfile(file,fullfile(meta,"dataset_"+id+"_"+names(j)));
end
keys = strip(readlines(fullfile(data,paths(1))));
keys(keys=="") = [];
assert(numel(unique(keys))==n && numel(keys)==n,'PEAT:Index','Unexpected number of record names.');
idx = (1:n)';
if id==12
    assert(all(matches(keys,regexpPattern('[a-z][0-9]+[ls]'))),'PEAT:Index','Unexpected CinC2015 record name.');
    labels = readtable(fullfile(data,paths(2)),'ReadVariableNames',false,'TextType','string','Delimiter',',');
    [ok,pos] = ismember(keys,labels.Var1);
    assert(all(ok) && height(labels)==n && all(ismember(labels.Var3,[0 1])),'PEAT:Labels','Invalid ALARMS.');
    truth = logical(labels.Var3(pos));
    split = repmat("training",n,1);
    vt = strcmpi(labels.Var2(pos),"Ventricular_Tachycardia");
    include = vt & ~ismember(keys,["v400s","v774s"]);
    fileName = "training/"+keys;
    ds = dataset_adaptor_12(fullfile(root,'datasets'));
else
    assert(all(matches(keys,regexpPattern('waveforms/[A-Za-z0-9_]+/[A-Za-z0-9_]+'))),'PEAT:Index','Unexpected VTaC path.');
    labels = readtable(fullfile(data,paths(2)),'TextType','string','ReadVariableNames',true,'Delimiter',',');
    splits = readtable(fullfile(data,paths(3)),'TextType','string','ReadVariableNames',true,'Delimiter',',');
    [ok,pos] = ismember(keys,"waveforms/"+labels.record+"/"+labels.event);
    [known,order] = ismember(keys,"waveforms/"+splits.record+"/"+splits.event);
    assert(all(ok & known) && height(labels)==n && height(splits)==n,'PEAT:Labels','Incomplete VTaC metadata.');
    value = lower(string(labels.decision(pos)));
    split = string(splits.split(order));
    assert(all(ismember(value,["true","false"])) && all(ismember(split,["test","train","val"])),'PEAT:Labels','Invalid VTaC labels or split.');
    truth = value=="true";
    vt = true(n,1);
    fileName = keys;
    % Section 2.2.3 includes the four test exclusions at the end.
    exclude = [74 146 903 1084 1185 1186 1187 1188 1317 1581 2067 2069 2070 ...
        2456 2591 2905 3318 3379 4107 4108 4823 5014 1398 1399 3657 3710];
    include = ~ismember(idx,exclude);
    ds = dataset_adaptor_11(fullfile(root,'datasets'));
end
records = table(idx,fileName,split,truth,include);
if isnumeric(selection)
    validateattributes(selection,{'numeric'},{'real','vector','positive','integer','<=',n,'nonempty'});
    use = selection(:);
    assert(all(vt(use)) && (options.includeExcluded || all(include(use))), ...
        'PEAT:Excluded','Choose eligible VT records using the original RECORDS indices.');
else
    group = string(selection);
    assert(isscalar(group) && (group=="all" || (id==11 && any(group==["test","train","val"]))), ...
        'PEAT:Selection','Specify record indices, all, or a VTaC split (train/val/test).');
    use = find(vt & (include | options.includeExcluded) & (group=="all" | split==group));
end
records = records(use,:);
if options.download
    status = ds.download_dataset(struct('mode','records','record_indices',use));
    if ~isempty(status.errors), error('PEAT:Download','%s',strjoin(status.errors,newline)); end
end
end
