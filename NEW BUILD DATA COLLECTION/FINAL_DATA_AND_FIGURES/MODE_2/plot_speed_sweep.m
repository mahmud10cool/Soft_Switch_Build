function out = plot_speed_sweep(listFile)
%PLOT_SPEED_SWEEP  Transition time and friction against speed, from capture_speed_sweep.m.
%   plot_speed_sweep              newest data/*_speedsweep.mat
%   plot_speed_sweep(file)        that list
%
% Transition time (chamber files): from the moment oil starts to flow through the pump
% (the shaft torque jump after the first valve command) until the chamber is within
% railTol of the new rail. A switch with no torque jump (the chamber dumped straight to
% the rail, no work through the pump) or one where the chamber was already 80 % of the
% way when the flow started is left out and counted as "bad".
%
% Friction (chamber AND rail files): mean shaft torque over the last part of each dwell
% (SSV centred, bypass open, sitting on the new rail), minus the torque at rest with the
% Maxon off. Shown as a magnitude, at rail A and at rail B, against the measured speed.
%
% Saves <list>_transition.png, <list>_friction.png and <list>_results.csv.

skipPairs = 1;        % leave out this many up-and-down pairs at the start of each run
railTol   = 0.05;     % transition ends within this share of (B - A) of the new rail
jumpFrac  = 0.5;      % flow starts when the torque has made this share of its jump
jumpMin   = 0.25;     % N m, smaller torque jump = no flow through the pump (bad switch)
filtMs    = 15;       % ms torque filter (centred, no delay)
fricWin   = 0.25;     % s averaged for friction, ending fricGap before the next switch
fricGap   = 0.02;     % s

%% Load the list
folder = fileparts(mfilename('fullpath'));
if nargin < 1 || isempty(listFile)
    d = dir(fullfile(folder, 'data', '*_speedsweep.mat'));
    if isempty(d), error('No *_speedsweep.mat in %s', fullfile(folder, 'data')); end
    [~, i] = max([d.datenum]);  listFile = fullfile(d(i).folder, d(i).name);
end
listFile = char(listFile);
L = load(listFile);  sw = L.sweep;  info = L.info;
dataDir = fileparts(listFile);
ra = info.rail_a_psi;  rb = info.rail_b_psi;
upRail = 'b';  if ra > rb, upRail = 'a'; end
fprintf('Plotting %s (rails A %d, B %d psi)\n', listFile, ra, rb);

nS = numel(sw);
res = nan(nS, 12);   % cmd, speed, up mean, up std, dn mean, dn std, nBad, ssv up, ssv dn, fricA, fricB, speed during dwell
fA = cell(nS, 1);  fB = cell(nS, 1);
for k = 1:nS
    res(k, 1) = sw(k).speed_cmd;
    if isempty(sw(k).chamber_file), continue, end
    % --- transition time, chamber file ---
    C = load(fullfile(dataDir, sw(k).chamber_file));
    [tr, ssvOpen, nBad, fa, fb, spdC] = analyse(C, true);
    res(k, 2)  = abs(mean(C.P.speed_rpm));
    res(k, 3:6) = [mean(tr{1}), std(tr{1}), mean(tr{2}), std(tr{2})] * 1000;
    res(k, 7)  = nBad;
    res(k, 8:9) = [mean(ssvOpen{1}), mean(ssvOpen{2})] * 1000;
    fA{k} = fa;  fB{k} = fb;  sp = spdC;
    % --- friction also from the rail file ---
    if ~isempty(sw(k).rail_file) && exist(fullfile(dataDir, sw(k).rail_file), 'file')
        Rr = load(fullfile(dataDir, sw(k).rail_file));
        [~, ~, ~, fa, fb, spdR] = analyse(Rr, false);
        fA{k} = [fA{k}, fa];  fB{k} = [fB{k}, fb];  sp = [sp, spdR]; %#ok<AGROW>
    end
    res(k, 10:12) = [mean(fA{k}), mean(fB{k}), mean(sp)];
end

%% Figures
[~, n] = fileparts(listFile);
ok = ~isnan(res(:, 2));
x = res(ok, 2);
f1 = figure('Name', 'Transition time', 'Color', 'w', 'Position', [100 100 800 500]);
hold on; grid on
errorbar(x, res(ok, 3), res(ok, 4), 'o-', 'LineWidth', 1.6, 'DisplayName', 'Up (to the higher rail)');
errorbar(x, res(ok, 5), res(ok, 6), 's-', 'LineWidth', 1.6, 'DisplayName', 'Down (to the lower rail)');
plot(x, res(ok, 8), 'o--', 'DisplayName', 'Up: SSV open time');
plot(x, res(ok, 9), 's--', 'DisplayName', 'Down: SSV open time');
for k = find(ok & res(:, 7) > 0)'
    text(res(k, 2), max(res(k, [3 5])), sprintf('  %d bad', res(k, 7)), 'Color', [0.7 0 0], 'FontSize', 8);
end
xlabel('Measured shaft speed (rpm)'); ylabel('Time (ms)'); legend('Location', 'best');
title({sprintf('Transition time: flow starts (torque jump) -> chamber within %.0f %% of the new rail', 100*railTol), ...
       sprintf('rails A %d, B %d psi; mean \\pm std of the switches after pair %d', ra, rb, skipPairs)});

f2 = figure('Name', 'Friction', 'Color', 'w', 'Position', [150 120 800 500]);
hold on; grid on
xs = res(ok, 12);
plot(xs, res(ok, 10), 'o-', 'LineWidth', 1.6, 'DisplayName', sprintf('Rail A, %d psi', ra));
plot(xs, res(ok, 11), 's-', 'LineWidth', 1.6, 'DisplayName', sprintf('Rail B, %d psi', rb));
xlabel('Measured shaft speed (rpm)'); ylabel('|Shaft torque - torque at rest| (N m)'); legend('Location', 'best');
title('Friction torque: dwell (SSV centred, bypass open), Maxon-off zero removed');

exportgraphics(f1, fullfile(dataDir, [n '_transition.png']), 'Resolution', 150);
exportgraphics(f2, fullfile(dataDir, [n '_friction.png']), 'Resolution', 150);

%% Table
names = {'speed_cmd_rpm', 'speed_rpm', 'up_ms', 'up_std_ms', 'down_ms', 'down_std_ms', 'bad_switches', ...
         'ssv_open_up_ms', 'ssv_open_down_ms', sprintf('friction_A%d_Nm', ra), sprintf('friction_B%d_Nm', rb), 'speed_dwell_rpm'};
out = array2table(res, 'VariableNames', names);
writetable(out, fullfile(dataDir, [n '_results.csv']));
disp(out(:, [1 2 3 5 7 10 11]));
fprintf('Saved %s_transition.png, _friction.png and _results.csv\n', n);

    % Say why a switch was left out.
    function why(m, c, txt)
        dn = {'up', 'down'};
        fprintf('  %d rpm, switch %d (%s) is bad: %s\n', sw(k).speed_cmd, m, dn{c}, txt);
    end

    % One recording: transition times {up, down}, SSV open times, bad count, friction at A and B.
    function [tr, ssvOpen, nBad, fa, fb, spd] = analyse(S, doTrans)
        P = S.P;  E = S.E;  t = P.t_s;
        if ismember('rail_psi', P.Properties.VariableNames), pr = P.rail_psi; else, pr = P.chamber_psi; end
        tq = P.torque_nm;
        nf = 2*floor(filtMs/1000/median(diff(t))/2) + 1;
        if nf > 1, tq = movmean(movmedian(tq, nf), nf); end
        rest = 0;  if isfield(S.info, 'torque_rest'), rest = S.info.torque_rest; end
        coil = cellstr(E.coil);  on = logical(E.on);  no = E.switch_no;
        isS = strncmp(coil, 'SSV', 3);  isP = strncmp(coil, 'PRV', 3);
        tr = {[], []};  ssvOpen = {[], []};  nBad = 0;  fa = [];  fb = [];  spd = [];
        for m = 2*skipPairs + 1:max(no)
            e = no == m;
            iOn = find(e & isS & on, 1);  iOff = find(e & isS & ~on, 1);  iPrv = find(e & isP & on, 1);
            if isempty(iOn) || isempty(iOff) || isempty(iPrv), continue, end
            newR = lower(coil{iPrv}(end));  c = 1 + (newR ~= upRail);       % 1 up, 2 down
            tOn = E.t_s(iOn);  tOff = E.t_s(iOff);  tPrv = E.t_s(iPrv);
            iNext = find(E.t_s > tOff & no ~= m, 1);
            if isempty(iNext), tNext = t(end); else, tNext = min(E.t_s(iNext), t(end)); end
            p1 = ra;  p0 = rb;  if newR == 'b', p1 = rb; p0 = ra; end
            % friction: end of the dwell, sitting on the new rail
            w = t >= tNext - fricGap - fricWin & t < tNext - fricGap & t > tOff + 0.2;
            if any(w)
                v = abs(mean(tq(w)) - rest);
                if newR == 'a', fa(end+1) = v; else, fb(end+1) = v; end %#ok<AGROW>
                spd(end+1) = abs(mean(P.speed_rpm(w))); %#ok<AGROW>
            end
            if ~doTrans, continue, end
            ssvOpen{c}(end+1) = tOff - tOn;
            % transition: flow starts = torque jump after the first valve command
            tF = min(tOn, tPrv);
            b0 = t >= tF - 0.03 & t <= tF;  wj = find(t >= tF & t <= tF + 0.4 & t < tNext);
            if ~any(b0) || isempty(wj), continue, end
            % Only the driving direction counts (against friction): with ssv_to_prv > 0 the pump
            % first works against the blocked line, which moves the torque the other way.
            q0 = mean(tq(b0));  dq = -sign(q0 - rest)*(tq(wj) - q0);
            if max(dq) < jumpMin, nBad = nBad + 1; why(m, c, sprintf('torque jump only %.2f N m (needs %.2f)', max(dq), jumpMin)); continue, end              % no work through the pump
            tOpen = t(wj(find(dq >= jumpFrac*max(dq), 1)));
            pOpen = interp1(t, pr, tOpen);
            if (pOpen - p0)/(p1 - p0) > 0.8, nBad = nBad + 1; why(m, c, sprintf('chamber already at %.0f psi when the torque jumped', pOpen)); continue, end   % almost there already
            lvl = p1 - railTol*(p1 - p0);
            mm = find(t >= tOpen & t < tNext);
            hit = find(sign(pr(mm) - lvl) == sign(p1 - p0) | pr(mm) == lvl, 1);
            if isempty(hit)
                nBad = nBad + 1;  q = pr(mm);  if p1 > p0, q = max(q); else, q = min(q); end
                why(m, c, sprintf('chamber only got to %.0f psi (needs %.0f)', q, lvl));  continue
            end                    % never reached the rail
            tr{c}(end+1) = t(mm(hit)) - tOpen;
        end
    end
end
