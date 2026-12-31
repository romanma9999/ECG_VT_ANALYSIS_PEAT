function level = peat_level(f0,m,p)
% Table 3. Negative decisions require two negative detectors for LVL1.
arguments
    f0 {mustBeMember(f0,[0 1])}
    m {mustBeMember(m,[0 1])}
    p {mustBeMember(p,[0 1])}
end
level = (~f0).*(1+m+p) + f0.*(3-2*p-m.*(~p));
end
