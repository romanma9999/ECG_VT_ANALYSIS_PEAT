function descriptor = policy_pipeline_registry_descriptor_validator(descriptor)
% POLICY_PIPELINE_REGISTRY_DESCRIPTOR_VALIDATOR Validate the stable descriptor shape.
required = {'policy_id', 'version', 'stage', 'implementation_name', ...
    'implementation_handle', 'supported_input_domains', 'supported_source_ids', ...
    'required_inputs', 'produced_outputs', 'required_capabilities', ...
    'produced_capabilities', 'uses_selected_beat_reducer', ...
    'owned_reducer_id', 'temporal_scope', 'score_semantics', ...
    'score_direction', 'raw_score_comparison_scope', 'defaults', 'validator'};
if ~isstruct(descriptor) || ~isscalar(descriptor) || ~all(isfield(descriptor, required))
    error('policy_pipeline_registry:InvalidDescriptor', ...
        'Policy-pipeline descriptors must contain the complete stable contract.');
end
if isempty(descriptor.policy_id) || isempty(descriptor.version) || ...
        isempty(descriptor.stage) || ~isa(descriptor.implementation_handle, 'function_handle')
    error('policy_pipeline_registry:InvalidDescriptor', ...
        'Descriptor identity, version, stage, and implementation handle are required.');
end
if ~isa(descriptor.validator, 'function_handle') || ...
        ~isscalar(descriptor.uses_selected_beat_reducer)
    error('policy_pipeline_registry:InvalidDescriptor', ...
        'Descriptor validator and reducer-ownership metadata are invalid.');
end
stage = char(string(descriptor.stage));
stages = {'score_source', 'beat_reducer', 'anomaly_decision_policy', ...
    'evidence_profile', 'decision_policy'};
if ~ismember(stage, stages)
    error('policy_pipeline_registry:InvalidDescriptor', ...
        'Descriptor stage is not part of the canonical execution pipeline.');
end
list_fields = {'required_inputs', 'produced_outputs', ...
    'required_capabilities', 'produced_capabilities'};
for idx = 1:numel(list_fields)
    values = descriptor.(list_fields{idx});
    if ~iscell(values) || ~all(cellfun(@(x) ischar(x) || ...
            (isstring(x) && isscalar(x)), values))
        error('policy_pipeline_registry:InvalidDescriptor', ...
            'Descriptor %s must be a cell array of text values.', list_fields{idx});
    end
end
validate_stage_contract(descriptor, stage);
validate_score_semantics_contract(descriptor, stage);
scope = char(string(descriptor.temporal_scope));
if strcmp(stage, 'evidence_profile')
    if ~ismember(scope, {'whole_record', 'decision_window'})
        error('policy_pipeline_registry:InvalidDescriptor', ...
            'Evidence profiles must declare whole_record or decision_window scope.');
    end
elseif ~isempty(scope)
    error('policy_pipeline_registry:InvalidDescriptor', ...
        'Only evidence-profile descriptors may declare temporal_scope.');
end
end

function validate_score_semantics_contract(descriptor, stage)
fields = {'score_semantics', 'score_direction', 'raw_score_comparison_scope'};
values = cellfun(@(name) text_scalar(descriptor.(name), name), fields, ...
    'UniformOutput', false);
if ~strcmp(stage, 'decision_policy')
    if any(~cellfun(@isempty, values))
        error('policy_pipeline_registry:InvalidDescriptor', ...
            'Only decision-policy descriptors may declare score semantics.');
    end
    return;
end

switch char(string(descriptor.policy_id))
    case 'F0'
        expected = {'binary_decision', 'higher_is_true_alarm', 'same_semantics'};
    case 'F0_confirmed'
        expected = {'bounded_support', 'higher_is_true_alarm', ...
            'same_evidence_profile'};
    case 'F0_refined'
        expected = {'ranking_score', 'higher_is_true_alarm', ...
            'same_policy_config'};
    case {'F0_detector_consistency', ...
            'F0_polarity_conditional_confidence'}
        expected = {'binary_decision', 'higher_is_true_alarm', ...
            'same_semantics'};
    otherwise
        error('policy_pipeline_registry:InvalidDescriptor', ...
            'Decision-policy score semantics are not defined for %s.', ...
            char(string(descriptor.policy_id)));
end
if ~isequal(values, expected)
    error('policy_pipeline_registry:InvalidDescriptor', ...
        ['Decision-policy score semantics must match the canonical mapping ' ...
        'for %s.'], char(string(descriptor.policy_id)));
end
end

function value = text_scalar(raw, field_name)
if ~(ischar(raw) || (isstring(raw) && isscalar(raw)))
    error('policy_pipeline_registry:InvalidDescriptor', ...
        'Descriptor %s must be a text scalar.', field_name);
end
value = char(string(raw));
end

function validate_stage_contract(descriptor, stage)
switch stage
    case 'score_source'
        required_input = 'normalized_detector_result';
        produced_output = 'score_source';
    case 'beat_reducer'
        required_input = 'score_source';
        produced_output = 'beat_score_result';
    case 'anomaly_decision_policy'
        required_input = '';
        produced_output = 'anomaly_decision_result';
    case 'evidence_profile'
        required_input = 'anomaly_decision_result';
        produced_output = 'evidence_result';
    case 'decision_policy'
        required_input = 'f0_state';
        produced_output = 'final_pipeline_result';
end
if (~isempty(required_input) && ...
        ~any(strcmp(descriptor.required_inputs, required_input))) || ...
        ~any(strcmp(descriptor.produced_outputs, produced_output))
    error('policy_pipeline_registry:InvalidDescriptor', ...
        'Descriptor inputs and outputs do not match its stage contract.');
end
end
