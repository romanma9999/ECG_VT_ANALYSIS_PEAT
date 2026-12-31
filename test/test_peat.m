function test_peat()
% Exercise the VT decision rules independently of the native TM implementation.
test_levels();
test_score();
test_consensus();
test_causal_window();
test_reducers();
test_invalid_inputs();
fprintf('test_peat passed (6 groups).\n');
end

function test_levels()
f = [0 0 0 0 1 1 1 1];
m = [0 0 1 1 0 0 1 1];
p = [0 1 0 1 0 1 0 1];
assert(isequal(peat_level(f,m,p),[1 2 2 3 3 1 2 1]));
end

function test_score()
s = peat_score([1;1;0;0;1],[1;0;1;0;1]);
assert(isequal([s.N s.TP s.TN s.FP s.FN],[5 2 1 1 1]));
assert(s.accuracy==.6 && s.sensitivity==2/3 && s.specificity==.5);
assert(s.falseAmongConfirmed==1/3 && s.trueAmongRejected==1/2);
assert(s.CinC==300/9 && s.precision==2/3 && s.F1==2/3);
s = peat_score(1,0);
assert(isnan(s.specificity) && s.CinC==0);
end

function test_consensus()
mask = logical([1 0;1 1;1 1;1 1;0 1]);
c = calculate_sustained_multilead_consensus(mask,4,2,4);
assert(~any(c.confirmed_anomalous_beat_mask));
assert(isequal(c.lead_support_count,[1;2;2;2;1]));
c = calculate_sustained_multilead_consensus(mask,4,2,3);
assert(isequal(c.confirmed_anomalous_beat_mask,all(mask,2)));
c = calculate_sustained_multilead_consensus(mask(:,1),4,2,4);
assert(isequal(c.confirmed_anomalous_beat_mask,mask(:,1)));
end

function test_causal_window()
% Alarm at 6 s. A fourth positive beat after the alarm cannot complete the run.
d = fixture([0 0 0 1 1 1 1]);
t.window_metadata.model_window_sec = [5 6];
s = peat_evidence(d,t,'max',1,[4 2 4]);
assert(~s.presence && numel(s.ids)==6 && sum(s.overlap)==1);
d = fixture([0 0 1 1 1 1 0]);
s = peat_evidence(d,t,'max',1,[4 2 4]);
assert(s.presence && s.ends(end)==6 && nnz(s.states.confirmed_anomalous_beat_mask)==4);
end

function test_reducers()
d = fixture(zeros(1,7));
for j=1:2
    d.generic_detector_result.score_sources.values_by_lead{j}(1:100:end) = 1;
end
t.window_metadata.model_window_sec = [5 6];
m = peat_evidence(d,t,'max',.75,[4 2 4]);
p = peat_evidence(d,t,'p95',.5,[4 2 4]);
assert(m.presence && ~p.presence && all(m.beats==1,'all') && all(p.beats==0,'all'));
end

function d = fixture(scores)
v = repelem(scores(:),100);
a.primitive_to_beat = repelem((1:numel(scores))',100);
src = struct('source_id','raw_anomaly','input_domain','sample_stream', ...
    'values_by_lead',{{v,v}},'alignment_by_lead',{{a,a}},'diagnostics',struct());
payload = struct('execution_id','test-stream','algorithm','htm','variant','sample_stream', ...
    'fs',100,'lead_names',{{'II','V'}},'lead_types',{{'ECG','ECG'}}, ...
    'beat_start_idx',(1:100:numel(v))','beat_end_idx',(100:100:numel(v))', ...
    'score_sources',src,'diagnostics',struct(),'runtime_sec',1);
d.generic_detector_result = build_normalized_detector_result(payload);
d.record_window_summary.total_samples_full = numel(v);
end

function test_invalid_inputs()
assert_throws(@() peat_score([1;0],1),'PEAT:Size');
assert_throws(@() calculate_sustained_multilead_consensus(true(4,2),4,3,4), ...
    'calculate_sustained_multilead_consensus:ConsensusLeadCountExceeded');
assert_throws(@() calculate_sustained_multilead_consensus(true(4,2),0,2,4), ...
    'calculate_sustained_multilead_consensus:InvalidParameter');
end
