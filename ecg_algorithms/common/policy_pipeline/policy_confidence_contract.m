function confidence = policy_confidence_contract(action, varargin)
% POLICY_CONFIDENCE_CONTRACT Construct generic policy confidence metadata.
% Reference: ./specs/evaluation/ecg_eval_spec.md.

switch char(lower(string(action)))
    case 'schema_version'
        confidence = 'policy_confidence.v1';
    case 'not_applicable'
        confidence = validate_confidence(struct( ...
            'schema_version', 'policy_confidence.v1', ...
            'status', 'not_applicable', 'level', 'not_applicable', ...
            'target', '', 'semantics', '', 'evidence_present', NaN, ...
            'reason', 'decision_policy_does_not_define_confidence', ...
            'f0_window_sec', [NaN, NaN], 'evidence_result_id', ''));
    case 'create'
        confidence = validate_confidence(varargin{1});
    case 'validate'
        confidence = validate_confidence(varargin{1});
    otherwise
        error('policy_confidence_contract:BadAction', ...
            'Unsupported policy-confidence contract action.');
end
end

function value = validate_confidence(value)
id = 'policy_confidence_contract:InvalidConfidence';
required = {'schema_version', 'status', 'level', 'target', 'semantics', ...
    'evidence_present', 'reason', 'f0_window_sec', 'evidence_result_id'};
policy_pipeline_contract_support('require_fields', value, required, id, ...
    'confidence');
if ~strcmp(char(string(value.schema_version)), 'policy_confidence.v1')
    error('policy_confidence_contract:SchemaMismatch', ...
        'confidence.schema_version must be policy_confidence.v1.');
end
value.status = char(lower(string(value.status)));
value.level = char(lower(string(value.level)));
value.target = char(string(value.target));
value.semantics = char(string(value.semantics));
value.reason = char(string(value.reason));
value.evidence_result_id = policy_pipeline_contract_support('id', ...
    value.evidence_result_id, id, 'evidence_result_id', true);
if ~ismember(value.status, {'available', 'unavailable', 'not_applicable'}) || ...
        ~ismember(value.level, {'high', 'low', 'unavailable', 'not_applicable'})
    error(id, 'Confidence status or level is unsupported.');
end
switch value.status
    case 'available'
        if ~ismember(value.level, {'high', 'low'}) || ...
                ~strcmp(value.target, 'f0_decision') || isempty(value.semantics) || ...
                ~((islogical(value.evidence_present) || ...
                isnumeric(value.evidence_present)) && ...
                isscalar(value.evidence_present) && ...
                isfinite(value.evidence_present) && ...
                ismember(value.evidence_present, [false, true]))
            error(id, 'Available confidence requires high/low F0 evidence metadata.');
        end
        value.evidence_present = logical(value.evidence_present);
        validate_window(value.f0_window_sec, id);
    case 'unavailable'
        if ~strcmp(value.level, 'unavailable') || isempty(value.reason) || ...
                ~strcmp(value.target, 'f0_decision') || isempty(value.semantics)
            error(id, 'Unavailable confidence requires target, semantics, and reason.');
        end
        value.evidence_present = NaN;
        validate_optional_window(value.f0_window_sec, id);
    case 'not_applicable'
        if ~strcmp(value.level, 'not_applicable') || isempty(value.reason)
            error(id, 'Not-applicable confidence requires a reason.');
        end
        value.evidence_present = NaN;
        value.f0_window_sec = [NaN, NaN];
end
end

function validate_optional_window(value, id)
if isnumeric(value) && isequal(size(value), [1, 2]) && all(isnan(value))
    return;
end
validate_window(value, id);
end

function validate_window(value, id)
if ~(isnumeric(value) && isequal(size(value), [1, 2]) && ...
        all(isfinite(value)) && value(1) >= 0 && value(2) > value(1))
    error(id, 'f0_window_sec must be an increasing finite interval or unavailable.');
end
end
