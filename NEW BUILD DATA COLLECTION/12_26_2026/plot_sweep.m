function plot_sweep(f)
%PLOT_SWEEP  Overlay one up and one down switch per Maxon speed, from capture_sweep.m.
%   plot_sweep            newest data/*_sweep.mat
%   plot_sweep(file)      that file
% For every speed, all its switches after the first pair are lined up at the moment their
% SSV turns on and averaged, so each speed is one line (up switches left, down right).
% Each switch is drawn until the next switch starts (bypass closes), so every curve runs
% all the way to the new rail; a speed's mean line ends where its shortest switch ends.
% Dashed lines: when the SSV was told to centre (mean). Second figure: transition times
% against speed:
%   transition = PRV actually opens (the torque jump) -> chamber within railTol of the new
%                rail (first arrival). PRV delay = PRV command -> that torque jump.
%   SSV   = SSV on -> SSV off command (how long the motor path was open)

skipPairs = 1;      % leave out this many up-and-down pairs at the start of each speed
filtMs    = 25;     % torque filter window in ms (0 = raw)
pre       = 0.10;   % s shown before SSV on
post      = [];     % s shown after SSV on: [] = until the next switch (longest), or e.g. 0.7
xMax      = 3.0;    % s, never show more than this after SSV on
railTol   = 0.05;   % transition ends when the chamber is this close to the new rail (share of A-B)
jumpFrac  = 0.5;    % PRV open = torque has moved this share of its biggest change after the command

%% Load
folder = fileparts(mfilename('fullpath'));
if nargin < 1 || strlength(string(f)) == 0
    d = [dir(fullfile(folder, 'data', '*_sweep.mat')); dir(fullfile(folder, '*_sweep.mat'))];
    if isempty(d), error('No *_sweep.mat found in %s\\data', folder); end
    [~, i] = max([d.datenum]);  f = fullfile(d(i).folder, d(i).name);
end
f = char(f);
fprintf('Plotting %s\n', f);
S = load(f);  R = S.R;  info = S.info;
ra = info.auto.rail_a_psi;  rb = info.auto.rail_b_psi;
upRail = "a"; if rb > ra, upRail = "b"; end
railPsi = @(r) ra * (r == "a") + rb * (r == "b");
[~, recName] = fileparts(f);

nS = numel(R);
spdAbs = zeros(1, nS);
for k = 1:nS, v = str2double(string(R(k).speed)); if ~isnan(v), spdAbs(k) = abs(v); end, end
[~, ord] = sort(spdAbs); cols = zeros(nS, 3);
cmap = turbo(max(nS + 1, 2)); cmap = cmap(2:end, :);   % one distinct colour per speed, by speed
cols(ord, :) = cmap(1:nS, :);
for k = 1:nS, if string(R(k).speed) == "off", cols(k, :) = [0 0 0]; end, end
dirName = {'up', 'down'};
nBack = zeros(nS, 2);                % switches whose SSV was centred by the motor time limit
motorMs = NaN; if isfield(info, 'timing') && isfield(info.timing, 'motor'), motorMs = info.timing.motor; end
xEnd = [0 0];
lab = strings(1, nS);  x = zeros(1, nS);
M = nan(nS, 6);                      % [up, down transition, up, down SSV open, up, down PRV delay] ms

fig = figure('Name', ['Speed sweep: ' recName], 'Color', 'w', 'Position', [100 50 1300 900]);
tl = tiledlayout(fig, 3, 2, 'TileSpacing', 'compact');
ax = gobjects(3, 2);
for q = 1:6, ax(q) = nexttile(tl, q); hold(ax(q), 'on'); grid(ax(q), 'on'); end
ax = reshape(ax, 2, 3)';             % ax(row, col)

for k = 1:nS
    sp = string(R(k).speed);
    if sp == "off", lab(k) = "Maxon off"; x(k) = 0; else, lab(k) = sp + " rpm"; x(k) = abs(str2double(sp)); end
    P = R(k).P;  E = R(k).E;
    if height(P) < 10 || height(E) == 0, continue, end
    t = P.t_s;
    tq = P.torque_nm;
    nf = 2*floor(filtMs/1000 / median(diff(t)) / 2) + 1;
    if nf > 1, tq = movmean(movmedian(tq, nf), nf); end
    if ismember('rail_psi', P.Properties.VariableNames), pr = P.rail_psi; else, pr = P.chamber_psi; end
    Y = [pr, P.speed_rpm, tq];
    dt = median(diff(t));
    if isempty(post), tg = (-pre:dt:xMax)'; else, tg = (-pre:dt:post)'; end
    acc = {zeros(numel(tg), 3), zeros(numel(tg), 3)};  cnt = [0 0];
    good = {true(numel(tg), 1), true(numel(tg), 1)};       % samples that every switch has
    tOffAll = {[], []};  t90All = {[], []};  dlyAll = {[], []};
    coil = string(E.coil);
    for sw = unique(E.switch_no(E.switch_no > 2*skipPairs))'
        e = E.switch_no == sw;
        iOn  = find(e & E.on & startsWith(coil, "SSV"), 1);
        iOff = find(e & ~E.on & startsWith(coil, "SSV"), 1);
        iPrv = find(e & E.on & startsWith(coil, "PRV"), 1);
        if isempty(iOn) || isempty(iOff) || isempty(iPrv), continue, end
        newRail = extractAfter(coil(iPrv), "PRV_");
        oldRail = "a"; if newRail == "a", oldRail = "b"; end
        c = 2 - (newRail == upRail);          % 1 = up, 2 = down
        tOn = E.t_s(iOn);
        if tOn - pre < t(1), continue, end
        iNext = find(E.switch_no > sw & E.t_s > E.t_s(iOff), 1);   % first coil change of the next switch
        if isempty(iNext), tEnd = t(end); else, tEnd = E.t_s(iNext); end
        Yi = interp1(t - tOn, Y, tg);                       % NaN past the end of the record
        Yi(tg > tEnd - tOn, :) = NaN;
        ok = all(~isnan(Yi), 2);  good{c} = good{c} & ok;
        Yi(~ok, :) = 0;
        acc{c} = acc{c} + Yi;  cnt(c) = cnt(c) + 1;
        tOffAll{c}(end+1) = E.t_s(iOff) - tOn;
        if ~isnan(motorMs) && abs(1000*(E.t_s(iOff) - max(tOn, E.t_s(iPrv))) - motorMs) < 3
            nBack(k, c) = nBack(k, c) + 1;               % centred by the time limit, not the pressure
        end
        % start: the PRV really opens = the shaft torque jumps
        tPrv = E.t_s(iPrv);
        b0 = t >= tPrv - 0.02 & t <= tPrv;  w = find(t >= tPrv & t <= tPrv + 0.4 & t < tEnd);
        if ~any(b0) || isempty(w), continue, end
        dq = abs(tq(w) - mean(tq(b0)));
        j = find(dq >= jumpFrac * max(dq), 1);
        tOpen = t(w(j));
        % end: first time the chamber is within railTol of the new rail
        p0 = railPsi(oldRail);  p1 = railPsi(newRail);  lvl = p1 - railTol * (p1 - p0);
        m = t >= tOpen & t < tEnd;
        hit = find(sign(pr(m) - lvl) == sign(p1 - p0) | pr(m) == lvl, 1);
        dlyAll{c}(end+1) = tOpen - tPrv;
        if ~isempty(hit), tm = t(m); t90All{c}(end+1) = tm(hit) - tOpen; end
    end
    for c = 1:2
        if cnt(c) == 0, continue, end
        Ym = acc{c} / cnt(c);  Ym(~good{c}, :) = NaN;
        iLast = find(good{c}, 1, 'last'); if ~isempty(iLast), xEnd(c) = max(xEnd(c), tg(iLast)); end
        for q = 1:3
            plot(ax(q, c), tg, Ym(:, q), 'Color', cols(k, :), 'LineWidth', 1.2, ...
                 'DisplayName', sprintf('%s (%d)', lab(k), cnt(c)));
        end
        xline(ax(1, c), mean(tOffAll{c}), '--', 'Color', cols(k, :), 'HandleVisibility', 'off');
        M(k, c)     = 1000 * mean(t90All{c});
        M(k, c + 2) = 1000 * mean(tOffAll{c});
        M(k, c + 4) = 1000 * mean(dlyAll{c});
        if numel(t90All{c}) < cnt(c)
            fprintf('%s %s: %d of %d switches never got within %.0f %% of the rail before the next switch\n', ...
                    lab(k), dirName{c}, cnt(c) - numel(t90All{c}), cnt(c), 100*railTol);
        end
    end
end

sensor = 'Chamber';
if isfield(info, 'pressure_sensor') && string(info.pressure_sensor) == "rail", sensor = 'Rail'; end
yl = {[sensor ' (psi)'], 'Speed (rpm)', sprintf('Torque (N m), %g ms filter', filtMs)};
for c = 1:2
    for q = 1:3
        xline(ax(q, c), 0, ':k', 'HandleVisibility', 'off');
        if isempty(post), xlim(ax(q, c), [-pre max(xEnd(c), 0.1)]); else, xlim(ax(q, c), [-pre post]); end
        if c == 1, ylabel(ax(q, c), yl{q}); end
    end
    xlabel(ax(3, c), 'Time from SSV on (s)');
end
title(ax(1, 1), sprintf('Up: rail %s to rail %s', upper(char(setdiff(["a" "b"], upRail))), upper(char(upRail))));
title(ax(1, 2), sprintf('Down: rail %s to rail %s', upper(char(upRail)), upper(char(setdiff(["a" "b"], upRail)))));
legend(ax(1, 1), 'Location', 'northwest', 'Interpreter', 'none');
title(tl, sprintf(['%s  (' sensor ' pressure; rails A %d psi, B %d psi; dashed = SSV off command; mean of switches after pair %d)'], ...
      recName, ra, rb, skipPairs), 'Interpreter', 'none');

%% Transition times against speed
fig2 = figure('Name', ['Transition times: ' recName], 'Color', 'w', 'Position', [150 100 800 500]);
hold on; grid on
[xs, o] = sort(x);
tolTxt = sprintf(' (PRV opens -> within %.0f %% of the new rail)', 100*railTol);
plot(xs, M(o, 1), 'o-',  'LineWidth', 1.8, 'DisplayName', ['Up transition' tolTxt]);
plot(xs, M(o, 2), 's-',  'LineWidth', 1.8, 'DisplayName', ['Down transition' tolTxt]);
plot(xs, M(o, 3), 'o--', 'LineWidth', 1.0, 'DisplayName', 'Up: SSV open time');
plot(xs, M(o, 4), 's--', 'LineWidth', 1.0, 'DisplayName', 'Down: SSV open time');
plot(xs, M(o, 5), 'o:',  'LineWidth', 1.0, 'DisplayName', 'Up: PRV delay (command -> torque jump)');
plot(xs, M(o, 6), 's:',  'LineWidth', 1.0, 'DisplayName', 'Down: PRV delay');
xticks(xs); xticklabels(lab(o));
xlabel('Maxon speed'); ylabel('Time (ms)'); legend('Location', 'best');
title(sprintf('Transition time against Maxon speed (%s)', recName), 'Interpreter', 'none');

fprintf('\n%-12s %10s %10s %10s %10s %10s %10s   %s\n', 'speed', 'up trans', 'down trans', ...
        'up SSV', 'down SSV', 'up PRVdly', 'dn PRVdly', 'centred by motor limit (up, down)');
for k = o(:)', fprintf('%-12s %7.0f ms %7.0f ms %7.0f ms %7.0f ms %7.0f ms %7.0f ms   %d, %d\n', ...
        lab(k), M(k, :), nBack(k, :)); end
if any(nBack(:)), fprintf(['Those switches did not reach the rail through the pump before the motor ' ...
        'limit (%d ms); the bypass finished them. Raise ''motor'' in capture_sweep.m.\n'], motorMs); end

[p, n] = fileparts(f);
exportgraphics(fig,  fullfile(p, [n '_overlay.png']), 'Resolution', 150);
exportgraphics(fig2, fullfile(p, [n '_times.png']),   'Resolution', 150);
fprintf('Saved %s_overlay.png and %s_times.png\n', n, n);
end
