function run_tests()
% Run all retained checks. No dataset, GitHub connection or compiled MEX needed.
root = setup_path();
previous = path;
cleanup = onCleanup(@() path(previous));
addpath(fullfile(root,'test'));
test_htm_canonical_foundation();
test_peat();
fprintf('All checks passed in both test suites.\n');
end
