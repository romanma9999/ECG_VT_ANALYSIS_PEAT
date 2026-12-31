function tf = htm_overlap_less_than_threshold(a, b, threshold)
% HTM_OVERLAP_LESS_THAN_THRESHOLD - True when overlap cardinality is below threshold.

if isempty(a) || isempty(b)
    tf = true;
    return;
end

threshold = double(threshold);
if ~(isfinite(threshold) && threshold > 0)
    tf = false;
    return;
end

if isnumeric(a) && isnumeric(b) && isvector(a) && isvector(b) && ~issparse(a) && ~issparse(b)
    a = double(a(:));
    b = double(b(:));
    if numel(a) > 1 && any(diff(a) < 0)
        a = sort(a);
    end
    if numel(b) > 1 && any(diff(b) < 0)
        b = sort(b);
    end

    ia = 1;
    ib = 1;
    na = numel(a);
    nb = numel(b);
    overlap = 0;

    while ia <= na && ib <= nb
        va = a(ia);
        vb = b(ib);
        if va == vb
            overlap = overlap + 1;
            if overlap >= threshold
                tf = false;
                return;
            end
            while ia <= na && a(ia) == va
                ia = ia + 1;
            end
            while ib <= nb && b(ib) == vb
                ib = ib + 1;
            end
        elseif va < vb
            ia = ia + 1;
        else
            ib = ib + 1;
        end
    end

    tf = true;
    return;
end

if issparse(a) && issparse(b) && isequal(size(a), size(b))
    tf = nnz(a & b) < threshold;
    return;
end

tf = numel(intersect(a(:), b(:))) < threshold;
end
