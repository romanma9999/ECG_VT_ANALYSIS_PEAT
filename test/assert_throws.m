function assert_throws(fn, expected_id)
% ASSERT_THROWS - Assert a function handle throws the expected error ID.
% MATLAB R2024b baseline.

thrown = false;
try
    fn();
catch ME
    thrown = true;
    assert(strcmp(ME.identifier, expected_id), ...
        'Expected error id %s but got %s (%s)', expected_id, ME.identifier, ME.message);
end
assert(thrown, 'Expected function to throw error id %s', expected_id);
end
