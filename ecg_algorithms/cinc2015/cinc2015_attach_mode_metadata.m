function decision = cinc2015_attach_mode_metadata(decision, mode_info, mode_window)
% CINC2015_ATTACH_MODE_METADATA Attach selected-mode provenance to a decision.
% Reference: ./specs/core/input_spec.md
% MATLAB R2024b baseline.

if ~isstruct(decision) || ~isscalar(decision)
    error('cinc2015_attach_mode_metadata:InvalidDecision', ...
        'decision must be a scalar struct. See ./specs/core/input_spec.md.');
end

decision.cinc2015_mode = char(string(mode_info.mode));
decision.cinc2015_mode_source = char(string(mode_info.mode_source));
decision.cinc2015_mode_explicit = logical(mode_info.mode_explicit);

if ~isfield(decision, 'window_metadata') || ~isstruct(decision.window_metadata)
    decision.window_metadata = struct();
end
decision.window_metadata.cinc2015_mode = decision.cinc2015_mode;
decision.window_metadata.cinc2015_mode_source = decision.cinc2015_mode_source;
decision.window_metadata.cinc2015_mode_explicit = decision.cinc2015_mode_explicit;
decision.window_metadata.cinc2015_mode_window = mode_window;

if ~isfield(decision, 'diagnostics') || ~isstruct(decision.diagnostics)
    decision.diagnostics = struct();
end
decision.diagnostics.cinc2015_mode = decision.cinc2015_mode;
decision.diagnostics.cinc2015_mode_source = decision.cinc2015_mode_source;
decision.diagnostics.cinc2015_mode_explicit = decision.cinc2015_mode_explicit;
decision.diagnostics.cinc2015_mode_window = mode_window;
end
