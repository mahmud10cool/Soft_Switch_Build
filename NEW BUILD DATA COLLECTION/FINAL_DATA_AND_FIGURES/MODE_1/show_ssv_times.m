function show_ssv_times(listFile)
%SHOW_SSV_TIMES  Prints the fixed SSV times capture_speed_sweep_mode1.m would learn. Does not touch the Pico.
%   show_ssv_times          newest data/*_speedsweep_mode1.mat that has recordings
%   show_ssv_times(file)    that list
% Same calculation (learnTimes) and defaults as capture_speed_sweep_mode1.m.
corrGain = 1.0;
minSsvMs    = 30;                  % ms, shortest SSV-on time allowed
outDir = fullfile(fileparts(mfilename('fullpath')), 'data');
if nargin < 1
    d = dir(fullfile(outDir, '*_speedsweep_mode1.mat'));
    [~, o] = sort([d.datenum], 'descend');  listFile = '';
    for i = o
        L = load(fullfile(outDir, d(i).name));
        if any(~cellfun(@isempty, {L.sweep.chamber_file})), listFile = d(i).name; break, end
    end
    if isempty(listFile), error('No mode 1 sweep with recordings in %s', outDir); end
end
if ~exist(listFile, 'file'), listFile = fullfile(outDir, listFile); end
L = load(listFile);
fprintf('From %s\nSSV on, ms:      used in that sweep     next run\n    rpm        up    down        up    down\n', listFile);
for k = 1:numel(L.sweep)
    if isempty(L.sweep(k).chamber_file), continue, end
    old = L.sweep(k).motorMs;                              % odd switches go up, even ones down
    new = learnTimes(fullfile(outDir, L.sweep(k).chamber_file), numel(old), corrGain, minSsvMs);
    fprintf('  %5d     %5.0f   %5.0f     %5.0f   %5.0f\n', L.sweep(k).speed_cmd, ...
            median(old(1:2:end)), median(old(2:2:end)), new(1), new(2));
end
end

function [ssvMs, tStart] = learnTimes(file, nSw, gain, minMs)
S = load(file);  P = S.P;  E = S.E;  t = P.t_s;  p = P.chamber_psi;
trq = movmean(P.torque_nm, 5);  trq = abs(trq - median(trq));   % 0 = usual friction level
ra = S.info.rail_a_psi;  rb = S.info.rail_b_psi;
coil = cellstr(E.coil);  on = logical(E.on);  no = E.switch_no;
new = nan(1, nSw);  tStart = nan(1, nSw);  toB = false(1, nSw);
for n = 1:nSw
    e = no == n;
    iOn = find(e & strncmp(coil, 'SSV', 3) & on, 1);  iOff = find(e & strncmp(coil, 'SSV', 3) & ~on, 1);
    iPrv = find(e & strncmp(coil, 'PRV', 3) & on, 1);
    if isempty(iOn) || isempty(iOff) || isempty(iPrv), continue, end
    tStart(n) = min(E.t_s(e));
    tOn = E.t_s(iOn);  tOff = E.t_s(iOff);
    toB(n) = lower(coil{iPrv}(end)) == 'b';
    p1 = ra;  p0 = rb;  if toB(n), p1 = rb; p0 = ra; end
    dirn = sign(p1 - p0);
    m = find(t >= tOn & t <= tOff + 0.12);
    if numel(m) < 50, continue, end
    tm = t(m);
    q = movmean(dirn*(p(m) - p1), 5);                      % < 0: not there yet, > 0: past the new rail
    [~, iS] = max(trq(m));  tStop = tm(iS);                % the pump stops: torque peak
    if tStop < tOff, continue, end                         % no clear torque peak
    iX = find(q(1:iS) >= 0, 1);
    if ~isempty(iX)
        tCross = tm(iX);                                   % went past
    else                                                   % stopped short: continue at its slope
        j = tm >= tStop - 0.035 & tm <= tStop - 0.005;
        c = polyfit(tm(j) - tStop, q(j), 1);
        tCross = tStop + min(0.1, max(0, -c(2)/max(c(1), 1e3)));
    end
    new(n) = 1000*((tOff - tOn) + gain*(tCross - tStop));
end
up = median(new(toB), 'omitnan');  dn = median(new(~toB), 'omitnan');
ssvMs = round(max(minMs, up))*toB + round(max(minMs, dn))*~toB;
if any(isnan(ssvMs)) || any(isnan(tStart)), error('Could not learn the times from %s', file); end
end
