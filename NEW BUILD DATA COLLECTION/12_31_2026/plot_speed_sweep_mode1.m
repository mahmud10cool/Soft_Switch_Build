function out = plot_speed_sweep_mode1(listFile)
%PLOT_SPEED_SWEEP_MODE1  Mode 1 (pre/decompression) results from capture_speed_sweep_mode1.m.
%   plot_speed_sweep_mode1            newest data/*_speedsweep_mode1.mat
%   plot_speed_sweep_mode1(file)      that list
%
% Per switch (chamber files, first pair left out):
%   transition   pumping starts (shaft torque jump after SSV on, either sign) -> chamber
%                within railTol of the NEW rail (while the PRV is still on the old one)
%   SSV open     SSV on -> SSV off command
%   mismatch     chamber minus new rail just before the bypass opens (what is left to throttle)
%   overshoot    furthest the chamber went past the new rail before the bypass opened
% Friction (chamber AND rail files): |dwell torque - torque at rest| on rail A and rail B.
% A switch with no torque jump or that never gets within railTol is counted as "bad".
% Saves <list>_transition.png, _match.png, _friction.png and _results.csv.

skipPairs = 1;        % leave out this many up-and-down pairs at the start of each run
railTol   = 0.05;     % share of (B - A)
jumpFrac  = 0.5;      % pumping starts when the torque has made this share of its jump
jumpMin   = 0.15;     % N m, smaller jump = no pumping (bad switch)
filtMs    = 15;       % ms torque filter (centred)
fricWin   = 0.25;     % s averaged for friction, ending fricGap before the next switch
fricGap   = 0.02;     % s

%% Load the list
folder = fileparts(mfilename('fullpath'));
if nargin < 1 || isempty(listFile)
    d = dir(fullfile(folder, 'data', '*_speedsweep_mode1.mat'));
    if isempty(d), error('No *_speedsweep_mode1.mat in %s', fullfile(folder, 'data')); end
    [~, i] = max([d.datenum]);  listFile = fullfile(d(i).folder, d(i).name);
end
listFile = char(listFile);
L = load(listFile);  sw = L.sweep;  info = L.info;
dataDir = fileparts(listFile);
ra = info.rail_a_psi;  rb = info.rail_b_psi;
upRail = 'b';  if ra > rb, upRail = 'a'; end
fprintf('Plotting %s (mode 1, rails A %d, B %d psi)\n', listFile, ra, rb);

nS = numel(sw);
% cmd, speed, up tr, up std, dn tr, dn std, bad, ssv up, ssv dn, mism up, mism dn, over up, over dn, fricA, fricB, spd dwell
res = nan(nS, 16);
for k = 1:nS
    res(k, 1) = sw(k).speed_cmd;
    if isempty(sw(k).chamber_file), continue, end
    C = load(fullfile(dataDir, sw(k).chamber_file));
    [tr, so, mi, ov, nBad, fa, fb, sp] = analyse(C, true);
    res(k, 2) = abs(mean(C.P.speed_rpm));
    res(k, 3:6) = [mean(tr{1}), std(tr{1}), mean(tr{2}), std(tr{2})] * 1000;
    res(k, 7) = nBad;
    res(k, 8:13) = [1000*mean(so{1}), 1000*mean(so{2}), mean(mi{1}), mean(mi{2}), mean(ov{1}), mean(ov{2})];
    if ~isempty(sw(k).rail_file) && exist(fullfile(dataDir, sw(k).rail_file), 'file')
        Rr = load(fullfile(dataDir, sw(k).rail_file));
        [~, ~, ~, ~, ~, fa2, fb2, sp2] = analyse(Rr, false);
        fa = [fa, fa2];  fb = [fb, fb2];  sp = [sp, sp2]; %#ok<AGROW>
    end
    res(k, 14:16) = [mean(fa), mean(fb), mean(sp)];
end

%% Figures
[~, n] = fileparts(listFile);
ok = ~isnan(res(:, 2));  x = res(ok, 2);
f1 = figure('Name', 'Mode 1 transition', 'Color', 'w', 'Position', [100 100 800 500]);
hold on; grid on
errorbar(x, res(ok, 3), res(ok, 4), 'o-', 'LineWidth', 1.6, 'DisplayName', 'Up (precompression)');
errorbar(x, res(ok, 5), res(ok, 6), 's-', 'LineWidth', 1.6, 'DisplayName', 'Down (decompression)');
plot(x, res(ok, 8), 'o--', 'DisplayName', 'Up: SSV open time');
plot(x, res(ok, 9), 's--', 'DisplayName', 'Down: SSV open time');
for k = find(ok & res(:, 7) > 0)'
    text(res(k, 2), max(res(k, [3 5])), sprintf('  %d bad', res(k, 7)), 'Color', [0.7 0 0], 'FontSize', 8);
end
xlabel('Measured shaft speed (rpm)'); ylabel('Time (ms)'); legend('Location', 'best');
title({sprintf('Mode 1: pumping starts (torque jump) -> chamber within %.0f %% of the new rail', 100*railTol), ...
       sprintf('rails A %d, B %d psi; mean \\pm std of the switches after pair %d', ra, rb, skipPairs)});

f2 = figure('Name', 'Mode 1 pressure match', 'Color', 'w', 'Position', [130 110 800 500]);
hold on; grid on
plot(x, res(ok, 10), 'o-', 'LineWidth', 1.6, 'DisplayName', 'Up: chamber - rail B when the bypass opens');
plot(x, res(ok, 11), 's-', 'LineWidth', 1.6, 'DisplayName', 'Down: chamber - rail A when the bypass opens');
plot(x, res(ok, 12), 'o--', 'DisplayName', 'Up: overshoot past rail B');
plot(x, res(ok, 13), 's--', 'DisplayName', 'Down: overshoot past rail A');
yline(0, 'k:', 'HandleVisibility', 'off');
xlabel('Measured shaft speed (rpm)'); ylabel('psi'); legend('Location', 'best');
title('Mode 1: how well the chamber matches the new rail (0 = no throttling left)');

f3 = figure('Name', 'Mode 1 friction', 'Color', 'w', 'Position', [160 120 800 500]);
hold on; grid on
xs = res(ok, 16);
plot(xs, res(ok, 14), 'o-', 'LineWidth', 1.6, 'DisplayName', sprintf('Rail A, %d psi', ra));
plot(xs, res(ok, 15), 's-', 'LineWidth', 1.6, 'DisplayName', sprintf('Rail B, %d psi', rb));
xlabel('Measured shaft speed (rpm)'); ylabel('|Shaft torque - torque at rest| (N m)'); legend('Location', 'best');
title('Friction torque: dwell (SSV centred, bypass open), Maxon-off zero removed');

exportgraphics(f1, fullfile(dataDir, [n '_transition.png']), 'Resolution', 150);
exportgraphics(f2, fullfile(dataDir, [n '_match.png']), 'Resolution', 150);
exportgraphics(f3, fullfile(dataDir, [n '_friction.png']), 'Resolution', 150);

names = {'speed_cmd_rpm', 'speed_rpm', 'up_ms', 'up_std_ms', 'down_ms', 'down_std_ms', 'bad_switches', ...
         'ssv_open_up_ms', 'ssv_open_down_ms', 'mismatch_up_psi', 'mismatch_down_psi', ...
         'overshoot_up_psi', 'overshoot_down_psi', sprintf('friction_A%d_Nm', ra), ...
         sprintf('friction_B%d_Nm', rb), 'speed_dwell_rpm'};
out = array2table(res, 'VariableNames', names);
writetable(out, fullfile(dataDir, [n '_results.csv']));
disp(out(:, [1 2 3 5 7 10 11 12 13 14 15]));
fprintf('Saved %s_transition.png, _match.png, _friction.png and _results.csv\n', n);

    function [tr, so, mi, ov, nBad, fa, fb, spd] = analyse(S, doTrans)
        P = S.P;  E = S.E;  t = P.t_s;
        if ismember('rail_psi', P.Properties.VariableNames), pr = P.rail_psi; else, pr = P.chamber_psi; end
        tq = P.torque_nm;
        nf = 2*floor(filtMs/1000/median(diff(t))/2) + 1;
        if nf > 1, tq = movmean(movmedian(tq, nf), nf); end
        rest = 0;  if isfield(S.info, 'torque_rest'), rest = S.info.torque_rest; end
        coil = cellstr(E.coil);  on = logical(E.on);  no = E.switch_no;
        isS = strncmp(coil, 'SSV', 3);  isP = strncmp(coil, 'PRV', 3);  isB = strncmp(coil, 'BYP', 3);
        tr = {[], []};  so = {[], []};  mi = {[], []};  ov = {[], []};  nBad = 0;  fa = [];  fb = [];  spd = [];
        for m = 2*skipPairs + 1:max(no)
            e = no == m;
            iOn = find(e & isS & on, 1);  iOff = find(e & isS & ~on, 1);  iPrv = find(e & isP & on, 1);
            if isempty(iOn) || isempty(iOff) || isempty(iPrv), continue, end
            newR = lower(coil{iPrv}(end));  c = 1 + (newR ~= upRail);
            tOn = E.t_s(iOn);  tOff = E.t_s(iOff);  tPrv = E.t_s(iPrv);
            iByp = find(e & isB & on & E.t_s >= tPrv);              % bypass coils switched after the PRV
            tByp = tPrv + 0.15;  if ~isempty(iByp), tByp = max(E.t_s(iByp)); end
            iNext = find(E.t_s > tByp & no ~= m, 1);
            if isempty(iNext), tNext = t(end); else, tNext = min(E.t_s(iNext), t(end)); end
            p1 = ra;  p0 = rb;  if newR == 'b', p1 = rb; p0 = ra; end
            w = t >= tNext - fricGap - fricWin & t < tNext - fricGap & t > tByp + 0.1;
            if any(w)
                v = abs(mean(tq(w)) - rest);
                if newR == 'a', fa(end+1) = v; else, fb(end+1) = v; end %#ok<AGROW>
                spd(end+1) = abs(mean(P.speed_rpm(w))); %#ok<AGROW>
            end
            if ~doTrans, continue, end
            so{c}(end+1) = tOff - tOn;
            dirn = sign(p1 - p0);
            mb = t >= tByp - 0.012 & t < tByp - 0.002;               % just before the bypass opens
            if any(mb), mi{c}(end+1) = mean(pr(mb)) - p1; end
            mo = t >= tOn & t < tByp;
            if any(mo), ov{c}(end+1) = max(0, max(dirn*(pr(mo) - p1))); end
            b0 = t >= tOn - 0.03 & t <= tOn;  wj = find(t >= tOn & t <= tOff + 0.1);
            if ~any(b0) || isempty(wj), continue, end
            dq = abs(tq(wj) - mean(tq(b0)));
            if max(dq) < jumpMin, nBad = nBad + 1; continue, end
            tP = t(wj(find(dq >= jumpFrac*max(dq), 1)));
            lvl = p1 - railTol*(p1 - p0);
            mm = find(t >= tP & t < tNext);
            hit = find(sign(pr(mm) - lvl) == dirn | pr(mm) == lvl, 1);
            if isempty(hit), nBad = nBad + 1; continue, end
            tr{c}(end+1) = t(mm(hit)) - tP;
        end
    end
end
