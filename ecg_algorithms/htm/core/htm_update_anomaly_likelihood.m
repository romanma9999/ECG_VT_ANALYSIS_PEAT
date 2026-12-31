function [score, state] = htm_update_anomaly_likelihood(state, anomaly_value)
% HTM_UPDATE_ANOMALY_LIKELIHOOD - Update anomaly likelihood tracker.
if state.stddev > 0
    z = (anomaly_value - state.mean) / state.stddev;
else
    z = inf;
end
likelihood = 1.0 - 0.5 * erfc(z / 1.4142);
combined = 1.0 - (1.0 - likelihood) * (1.0 - state.prev);
state.prev = likelihood;

diff_val = anomaly_value - state.mean;
incr = state.alpha * diff_val;
state.mean = state.mean + incr;
state.var = (1.0 - state.alpha) * (state.var + diff_val * incr);
state.mean = max(state.mean, 0.03);
state.var = max(state.var, 0.0003);
state.stddev = sqrt(state.var);
state.n_records = state.n_records + 1;

if state.n_records < state.period
    score = 0.0;
else
    score = log(1.0000000001 - combined) / -23.02585084720009;
end
end
