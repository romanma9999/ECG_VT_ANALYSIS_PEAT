function perm = htm_generate_deterministic_permutation(width, permutation_seed, stream_id)
% HTM_GENERATE_DETERMINISTIC_PERMUTATION - Deterministic Fisher-Yates shuffle.
% Pure MATLAB implementation with explicit uint32 arithmetic for reproducibility.

width = validate_positive_uint32_scalar(width, 'width');
permutation_seed = validate_nonnegative_uint32_scalar(permutation_seed, 'permutation_seed');
stream_id = validate_nonnegative_uint32_scalar(stream_id, 'stream_id');

perm = 1:double(width);
if width <= 1
    return;
end

state = derive_stream_state(permutation_seed, width, stream_id);
for i = double(width):-1:2
    state = xorshift32_next(state);
    swap_idx = 1 + double(rem(uint64(state), uint64(i)));
    tmp = perm(i);
    perm(i) = perm(swap_idx);
    perm(swap_idx) = tmp;
end
end

function state = derive_stream_state(permutation_seed, width, stream_id)
% DERIVE_STREAM_STATE - Support derive stream state within the ECG algorithm implementation.
state = uint32(hex2dec('811C9DC5'));
state = fnv1a_update(state, permutation_seed);
state = fnv1a_update(state, width);
state = fnv1a_update(state, stream_id);
if state == 0
    state = uint32(hex2dec('A341316C'));
end
state = xorshift32_next(state);
end

function state = fnv1a_update(state, value)
% FNV1A_UPDATE - Support fnv1a update within the ECG algorithm implementation.
state = bitxor(state, value);
state = multiply_uint32_mod(state, uint32(16777619));
end

function value = multiply_uint32_mod(a, b)
% MULTIPLY_UINT32_MOD - Support multiply uint32 mod within the ECG algorithm implementation.
mask32 = uint64(4294967295);
value = uint32(bitand(uint64(a) * uint64(b), mask32));
end

function state = xorshift32_next(state)
% XORSHIFT32_NEXT - Support xorshift32 next within the ECG algorithm implementation.
if state == 0
    state = uint32(hex2dec('A341316C'));
end
state = bitxor(state, bitshift(state, 13));
state = bitxor(state, bitshift(state, -17));
state = bitxor(state, bitshift(state, 5));
if state == 0
    state = uint32(hex2dec('A341316C'));
end
end

function value = validate_positive_uint32_scalar(value, name)
% VALIDATE_POSITIVE_UINT32_SCALAR - Validate positive uint32 scalar before processing continues.
if ~(isscalar(value) && isnumeric(value) && isfinite(value) && value > 0 && ...
        floor(value) == value && value <= double(intmax('uint32')))
    error(compose_error_id(name), ...
        '%s must be a positive integer scalar <= %u.', name, uint32(intmax('uint32')));
end
value = uint32(value);
end

function value = validate_nonnegative_uint32_scalar(value, name)
% VALIDATE_NONNEGATIVE_UINT32_SCALAR - Validate nonnegative uint32 scalar before processing continues.
if ~(isscalar(value) && isnumeric(value) && isfinite(value) && value >= 0 && ...
        floor(value) == value && value <= double(intmax('uint32')))
    error(compose_error_id(name), ...
        '%s must be a non-negative integer scalar <= %u.', name, uint32(intmax('uint32')));
end
value = uint32(value);
end

function error_id = compose_error_id(name)
% COMPOSE_ERROR_ID - Support compose error id within the ECG algorithm implementation.
error_id = ['htm_generate_deterministic_permutation:Bad', upper_first(name)];
end

function name = upper_first(name)
% UPPER_FIRST - Support upper first within the ECG algorithm implementation.
name = char(string(name));
if isempty(name)
    return;
end
name(1) = upper(name(1));
end
