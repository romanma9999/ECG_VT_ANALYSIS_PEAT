function txt = htm_core_build_diagnostics(cfg, delay_state, max_records_to_run)
% HTM_CORE_BUILD_DIAGNOSTICS - Build concise execution diagnostics string.

if delay_state.enabled
    delay_txt = sprintf('%d,', delay_state.values);
    delay_txt = delay_txt(1:end-1);
else
    delay_txt = 'disabled';
end
txt = sprintf('bridge=thin;window=%d;sdr=%d;records=%d;delay=%s', ...
    double(cfg.window), double(cfg.sdr_size), max_records_to_run, delay_txt);
end
