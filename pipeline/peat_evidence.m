function s = peat_evidence(d,decision,reducer,cutoff,mkn)
% Use the offline analysis owners, independently of the visible lead pair.
base = cinc2015_fuzzy_plus_config('defaults');
raw = struct('score_source','raw_anomaly','beat_reducer',reducer, ...
    'anomaly_decision_policy','sustained_multilead_consensus','policy_execution',base.policy_execution);
raw.policy_execution.schema_version = 'policy_execution_config.v2';
raw.policy_execution.beat_thresholds = cutoff;
raw.policy_execution.anomaly_decision.min_consecutive_anomalous_beats_per_lead = mkn(1);
raw.policy_execution.anomaly_decision.min_consensus_leads = mkn(2);
raw.policy_execution.anomaly_decision.min_consecutive_consensus_beats = mkn(3);
cfg = normalize_detector_analysis_experiment_config(raw, ...
    struct('algorithm','htm','variant','sample_stream','input_domain','sample_stream'));
det = validate_normalized_detector_result(d.generic_detector_result);
desc = policy_pipeline_registry('descriptor','score_source','raw_anomaly');
src = desc.implementation_handle(det);
n = numel(det.lead_names);
ctx = build_policy_evidence_context(det.fs,double(d.record_window_summary.total_samples_full)/det.fs, ...
    base.evidence,n,decision);
p = resolve_policy_execution_parameters(cfg.execution_parameters,n);
scores = reduce_policy_pipeline_scores(det,src,reducer,p.beat_thresholds,p.reducer_params);
calls = execute_anomaly_decision_policy(det,scores,src,'sustained_multilead_consensus',p.policy);
ev = build_policy_evidence_result(calls,'f0_window_confirmed_beat_presence',ctx);
if ~strcmp(ev.evaluation_status,'available')
    error('paper_analysis_plot:Unavailable','Unavailable evidence: %s',ev.unavailable_reason);
end
m = ev.metrics;
eligible = m.causal_prefix_eligibility_mask;
s.ids = find(eligible);
s.starts = (scores.beat_start_idx(eligible)-1)/det.fs;
s.ends = scores.beat_end_idx(eligible)/det.fs;
s.beats = scores.per_lead_beat_anomaly(eligible,:);
s.cutoff = cutoff;
s.reducer = reducer;
s.presence = double(m.causal_confirmed_beat_presence);
s.overlap = m.f0_window_overlap_mask(eligible);
s.states = calculate_sustained_multilead_consensus(s.beats >= cutoff,mkn(1),mkn(2),mkn(3));
s.mkn = mkn;
s.source = det.score_sources(strcmp({det.score_sources.source_id},'raw_anomaly'));
end
