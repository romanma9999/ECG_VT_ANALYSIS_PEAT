function [encoding_sparse_idx, cpse_state, produced] = htm_core_compute_default_encoding( ...
        cpse_state, base_sparse_idx, encoding_width, sdr_sparsity)
% HTM_CORE_COMPUTE_DEFAULT_ENCODING - Build sparse encoding with optional CPSE.

encoding_sparse_idx = [];
produced = true;

if ~cpse_state.enabled
    encoding_sparse_idx = base_sparse_idx(:);
    return;
end

cpse_state.buffer{end + 1} = sparse_to_mask(base_sparse_idx, encoding_width); %#ok<AGROW>
if cpse_state.current_len == cpse_state.cpse_len
    sdr_encoded = position_encoder(cpse_state.buffer, cpse_state.permutation_pos);
    cpse_mask = cpse_encoder( ...
        sdr_encoded, double(cpse_state.cpse_len), double(sdr_sparsity), cpse_state.permutation_cpse);
    encoding_sparse_idx = find(cpse_mask(:));
    cpse_state.buffer = cell(0, 1);
    cpse_state.current_len = 1;
else
    cpse_state.current_len = cpse_state.current_len + 1;
    produced = false;
end
end

function mask = sparse_to_mask(indices, width)
% SPARSE_TO_MASK - Support sparse to mask within the ECG algorithm implementation.
mask = false(1, width);
if isempty(indices)
    return;
end
mask(indices) = true;
end

function out = position_encoder(seq, permutation)
% POSITION_ENCODER - Support position encoder within the ECG algorithm implementation.
out = false(size(seq{1}));
for idx = 1:numel(seq)
    s = seq{idx};
    for rep = 1:idx
        s = s(permutation);
    end
    out = out | s;
end
end

function sdr_final = cpse_encoder(sdr_union, sdr_count, target_sparsity, permutation)
% CPSE_ENCODER - Support cpse encoder within the ECG algorithm implementation.
n = numel(sdr_union);
sdr_final = false(1, n);
pkz = sdr_union;
x = 1.0 - (1.0 - target_sparsity) ^ sdr_count;
coef = 0.5 * x * target_sparsity;
alg_type = 0;

while true
    pkz = pkz(permutation);
    if alg_type == 0
        sdr_final = sdr_final | (sdr_union & pkz);
        if nnz(sdr_final) / n > target_sparsity
            alg_type = 1;
        end
    else
        sdr_final = sdr_final & ~pkz;
        if nnz(sdr_final) / n < target_sparsity + coef
            break;
        end
    end
end
end
