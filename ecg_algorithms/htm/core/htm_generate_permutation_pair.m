function [position_perm, cpse_perm] = htm_generate_permutation_pair(encoding_width, permutation_seed)
% HTM_GENERATE_PERMUTATION_PAIR - Deterministic CPSE permutation pair.

position_perm = htm_generate_deterministic_permutation(encoding_width, permutation_seed, 1);
cpse_perm = htm_generate_deterministic_permutation(encoding_width, permutation_seed, 2);
end
