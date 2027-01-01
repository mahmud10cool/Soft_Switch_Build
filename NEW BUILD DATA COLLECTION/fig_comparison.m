function fig_comparison
%FIG_COMPARISON  Transition time and shaft energy against speed, mode 1 and mode 2.
%
% FRICTION is removed with one friction map for both modes, made from all speeds of both December 31
% sweeps (see "friction_map" at the end; fig_friction_map.m draws it). Below the slowest steady speed,
% about 550 rpm, the map is extrapolated.
%
% DATA FILES: every speed of both final sweeps, from FINAL_DATA_AND_FIGURES/MODE_1/data and
% FINAL_DATA_AND_FIGURES/MODE_2/data. The exact names are in "recordings" at the end of this script.
%
% Stand-alone: this file needs no other file except the recordings.
% Put it in NEW BUILD DATA COLLECTION (or in FINAL_DATA_AND_FIGURES) and press Run.
% It saves fig_comparison.pdf, .eps and .png next to this file, and fig_comparison.csv
% with the numbers behind the plot.

%% ------------------------------ Settings ------------------------------
pairs     = [2 3];                  % up-and-down pairs used (pair 1 is left out)
showIdeal = true;                   % dashed lines: constant-speed time and direct-switching loss

rpmLim    = [400 1500];             % speed axis
timeLim   = [0 200];                % ms
corrLim   = [-6 6];                 % J, friction corrected
measLim   = [-15 0];                % J, as measured

figSize   = [3.5 4.4];              % in, width and height (3.5 = one IEEE column)
fontName  = 'Helvetica';
fontSize  = 8;                      % pt
lineWidth = 0.8;                    % pt
cMode     = [42 120 214; 235 104 52]/255;       % mode 1 blue, mode 2 orange
cInk      = [0.15 0.15 0.15];

%% ------------------------------ Read the data ------------------------------
here = fileparts(mfilename('fullpath'));
root = fullfile(here, 'FINAL_DATA_AND_FIGURES');
if ~exist(root, 'dir'), root = here; end
T = [];                                                             % one row per switch and recording
[map, slowest] = friction_map(root);                                % reads both sweeps
for mode = 1:2
    [folder, info, runs] = recordings(root, mode);                  % folder and file names
    info = fullfile(folder, info);
    rest = read_value(info, 'torque at rest');                      % N m, removed below
    dP   = (read_value(info, 'rail B') - read_value(info, 'rail A'))*6894.76;       % Pa
    for i = 1:size(runs, 1)
        ch = read_switches(fullfile(folder, runs{i,2}), pairs, rest);               % chamber run
        ra = read_switches(fullfile(folder, runs{i,3}), pairs, rest);               % rail-side run
        for q = 1:numel(pairs)
            for c = 1:2                                             % speed and torque repeat in the rail run
                a = numbers(ch(q,c), ch(q,c), map, slowest);  b = numbers(ra(q,c), ch(q,c), map, slowest);
                T = [T; mode c runs{i,1} a(1:5) dP*a(5)*1e-6/2
                        mode c runs{i,1} b(1) NaN b(3:4) NaN NaN];     %#ok<AGROW>
            end
        end
    end
end

% Mean, lowest and highest of the repeats. Columns: rpm, time, as measured, corrected, volume, direct loss
G = unique(T(:,1:3), 'rows');  N = size(G, 1);  m = nan(N, 6);  lo = m;  hi = m;
for g = 1:N
    X = T(all(T(:,1:3) == repmat(G(g,:), size(T,1), 1), 2), 4:9);
    for j = 1:6
        v = X(~isnan(X(:,j)), j);  m(g,j) = mean(v);  lo(g,j) = min(v);  hi(g,j) = max(v);
    end
end
volume = mean(m(:,5));  loss = mean(m(:,6));                        % averages of all the switches

%% ------------------------------ Draw ------------------------------
f = figure('Color', 'w', 'WindowStyle', 'normal', 'Units', 'inches', 'Position', [1 1 figSize], ...
    'PaperUnits', 'inches', 'PaperSize', figSize, 'PaperPosition', [0 0 figSize]);
if exist('theme') > 0, try, theme(f, 'light'); catch, end, end      %#ok<EXIST> % ignore dark mode
font = {'FontName', fontName, 'FontSize', fontSize};
left = 0.50;  bottom = 0.38;  top = 0.40;  gap = 0.28;  w = figSize(1) - left - 0.14;
h    = (figSize(2) - bottom - top - 2*gap)/3;
heads = {'(a) Transition time', '(b) Energy from oil to shaft, friction removed', '(c) Energy from oil to shaft, as measured'};
yName = {'10-90% time (ms)', 'Energy (J)', 'Energy (J)'};
yLims = {timeLim, corrLim, measLim};  ticks = {50, 2, 5};  col = [2 4 3];
dash  = {'--', 'Color', cInk, 'LineWidth', 0.6};

for r = 1:3
    ax = axes('Parent', f, 'Units', 'inches', 'Position', [left, bottom + (3-r)*(h+gap), w, h]);
    hold(ax, 'on');  j = col(r);
    if r == 1 && showIdeal                                          % 80 % of the oil at a constant speed
        x = linspace(520, rpmLim(2), 100);
        plot(ax, x, 0.8*volume./(0.8*x/60)*1000, dash{:});
    end
    if r == 2
        plot(ax, rpmLim, [0 0], '-', 'Color', [0.6 0.6 0.6], 'LineWidth', 0.5);
        if showIdeal, plot(ax, rpmLim, loss*[1 1], dash{:});  plot(ax, rpmLim, -loss*[1 1], dash{:}); end
    end
    for mode = 1:2
        for c = 1:2
            k = find(G(:,1) == mode & G(:,2) == c);
            for i = k'                                              % bar = lowest to highest
                plot(ax, m(i,1)*[1 1], [lo(i,j) hi(i,j)], '-', 'Color', cMode(mode,:), 'LineWidth', 0.5);
            end
            face = cMode(mode,:);  if c == 2, face = [1 1 1]; end
            plot(ax, m(k,1), m(k,j), '-o', 'Color', cMode(mode,:), 'MarkerFaceColor', face, ...
                'MarkerSize', 3, 'LineWidth', lineWidth);
        end
    end
    set(ax, font{:}, 'Box', 'off', 'TickDir', 'out', 'LineWidth', 0.5, 'TickLength', [0.01 0.01], ...
        'XColor', cInk, 'YColor', cInk, 'YGrid', 'on', 'GridColor', [0.8 0.8 0.8], 'GridAlpha', 0.6, ...
        'XLim', rpmLim, 'YLim', yLims{r}, 'XTick', rpmLim(1):200:rpmLim(2), 'YTick', yLims{r}(1):ticks{r}:yLims{r}(2));
    text(0, h + 0.07, heads{r}, 'Parent', ax, 'Units', 'inches', font{:}, 'Color', cInk, 'VerticalAlignment', 'baseline');
    ylabel(ax, yName{r}, font{:}, 'Units', 'inches', 'Position', [-0.36 h/2 0]);
    if r < 3, set(ax, 'XTickLabel', []); else, xlabel(ax, 'Shaft speed before the switch (rpm)', font{:}); end
end

% Legend, centred on top
a = axes('Parent', f, 'Units', 'inches', 'Position', [0 figSize(2)-0.18 figSize(1) 0.16]);
hold(a, 'on');
names = {'Mode 1', 'Mode 2', 'Up', 'Down', 'Ideal'};  x = [0.16 0.90 1.64 2.14 2.76];
if ~showIdeal, x = x + 0.33; end
plot(a, x(1) + [0 0.16], [0 0], 'Color', cMode(1,:), 'LineWidth', 1.5);
plot(a, x(2) + [0 0.16], [0 0], 'Color', cMode(2,:), 'LineWidth', 1.5);
plot(a, x(3) + 0.10, 0, 'o', 'Color', cInk, 'MarkerFaceColor', cInk,    'MarkerSize', 3);
plot(a, x(4) + 0.10, 0, 'o', 'Color', cInk, 'MarkerFaceColor', [1 1 1], 'MarkerSize', 3);
if showIdeal, plot(a, x(5) + [0 0.18], [0 0], dash{:}); end
for i = 1:4 + showIdeal
    text(x(i) + 0.20 + 0.02*(i == 5), 0, names{i}, 'Parent', a, font{:}, 'Color', cInk);
end
set(a, 'XLim', [0 figSize(1)], 'YLim', [-1 1], 'Visible', 'off');

%% ------------------------------ Save ------------------------------
out = fullfile(here, 'fig_comparison');
vec = {'-vector'};  if exist('OCTAVE_VERSION', 'builtin'), vec = {}; end   % needs R2021b or newer
print(f, [out '.pdf'], '-dpdf', vec{:});
print(f, [out '.eps'], '-depsc', '-loose', vec{:});
print(f, [out '.png'], '-dpng', '-r300');

%% ------------------------------ Numbers for the text ------------------------------
% Energy from the oil to the shaft, per switch: positive = captured, negative = given to the oil.
way = {'up', 'down'};
fprintf('Ideal: %.2f cm^3 of oil moved and %.2f J lost by direct switching (CALCULATED as 1/2*dP*dV,\n', volume, loss);
fprintf('with dV from the shaft revolutions), averages of all switches.\n\n');
line = '%d,%s,%d,%.0f,%.1f,%.2f,%.2f,%.3f\n';
head = 'mode,direction,rpm_setting,rpm_measured,t10_90_ms,E_as_measured_J,E_corrected_J,oil_volume_cm3';
fid = fopen([out '.csv'], 'w');  fprintf(fid, '%s\n', head);  fprintf('%s\n', head);
for g = 1:N
    v = {G(g,1), way{G(g,2)}, G(g,3), m(g,1), m(g,2), m(g,3), m(g,4), m(g,5)};
    fprintf(fid, line, v{:});  fprintf(line, v{:});
end
fclose(fid);
end

% ==========================================================================
function [map, slowest, S, ab, psi] = friction_map(root)
% THE FRICTION MAP, one for both modes: fitted to all speeds of both final December 31 sweeps.
%   map(n, p)  friction torque (N m, positive) at shaft speed n (rpm) and pressure p (psi)
%   slowest    slowest steady speed that was measured (rpm); below it the map is extrapolated
%   S          the measured points: [rail (1 low, 2 high), rpm, friction (N m), speed setting]
%   ab         the two curves: friction = ab(1,rail) + ab(2,rail)*sqrt(rpm)
%   psi        the two rail pressures
% Before each switch and after it the SSV is centered, so there is no pressure difference across the
% pump/motor, and all the torque the sensor reads is friction. Each rail gets one curve against
% speed. Between the two rail pressures the map is a straight line in pressure.
S = [];  psi = zeros(2, 2);
for mode = 1:2
    [folder, info, runs] = recordings(root, mode);
    info = fullfile(folder, info);
    rest = read_value(info, 'torque at rest');                          % N m, sensor reading at standstill
    psi(mode,:) = [read_value(info, 'rail A'), read_value(info, 'rail B')];     %#ok<AGROW>
    for i = 1:size(runs, 1)
        for j = 2:3                                                     % chamber run, rail-side run
            sw = read_switches(fullfile(folder, runs{i,j}), [2 3], rest);
            for q = 1:size(sw, 1)
                for c = 1:2                                             % 1 = up (low to high rail), 2 = down
                    s = sw(q,c);
                    before = s.t >= -0.090 & s.t < 0;                   % on the old rail
                    after  = s.t >= s.tOff + 0.200 & s.t <= s.tOff + 0.450;     % on the new rail
                    S = [S; c,     mean(s.rpm(before)), -mean(s.tq(before)), runs{i,1}
                            3 - c, mean(s.rpm(after)),  -mean(s.tq(after)),  runs{i,1}];     %#ok<AGROW>
                end
            end
        end
    end
end
psi = mean(psi, 1);                                                 % the sweeps differ by 3 psi
ab = zeros(2, 2);
for r = 1:2
    k = S(:,1) == r;
    ab(:,r) = [ones(nnz(k), 1), sqrt(S(k,2))] \ S(k,3);             % least-squares fit
end
slowest = min(S(:,2));
part  = @(p) min(max((p - psi(1))/(psi(2) - psi(1)), 0), 1);        % 0 = low rail, 1 = high rail
curve = @(r, n) ab(1,r) + ab(2,r)*sqrt(max(n, 0));
map   = @(n, p) (1 - part(p)).*curve(1, n) + part(p).*curve(2, n);
end

function [folder, info, runs] = recordings(root, mode)
% THE DATA FILES. Folder: FINAL_DATA_AND_FIGURES/MODE_1/data or FINAL_DATA_AND_FIGURES/MODE_2/data
%   info   the sweep's settings file: rail pressures and the torque reading at rest
%   runs   {speed setting, run with the pressure sensor on the CHAMBER, run with it on the RAIL SIDE}
% For every recording name below, two files are read: <name>_data.csv and <name>_coil_events.csv
folder = fullfile(root, sprintf('MODE_%d', mode), 'data');
if mode == 1
    info = '20261231_023452_speedsweep_mode1_parameters.txt';
    runs = {
         600, '20261231_023514_cycle_a_6_m1fix_A497_B1511psi_-514rpm',  '20261231_023750_cycle_a_6_m1rail_A497_B1511psi_-508rpm'
         700, '20261231_023530_cycle_a_6_m1fix_A497_B1511psi_-596rpm',  '20261231_023803_cycle_a_6_m1rail_A497_B1511psi_-594rpm'
         800, '20261231_023545_cycle_a_6_m1fix_A497_B1511psi_-682rpm',  '20261231_023816_cycle_a_6_m1rail_A497_B1511psi_-684rpm'
         900, '20261231_023600_cycle_a_6_m1fix_A497_B1511psi_-772rpm',  '20261231_023828_cycle_a_6_m1rail_A497_B1511psi_-771rpm'
        1000, '20261231_023615_cycle_a_6_m1fix_A497_B1511psi_-855rpm',  '20261231_023840_cycle_a_6_m1rail_A497_B1511psi_-861rpm'
        1100, '20261231_023630_cycle_a_6_m1fix_A497_B1511psi_-944rpm',  '20261231_023853_cycle_a_6_m1rail_A497_B1511psi_-955rpm'
        1200, '20261231_023645_cycle_a_6_m1fix_A497_B1511psi_-1032rpm', '20261231_023905_cycle_a_6_m1rail_A497_B1511psi_-1040rpm'
        1300, '20261231_023659_cycle_a_6_m1fix_A497_B1511psi_-1121rpm', '20261231_023917_cycle_a_6_m1rail_A497_B1511psi_-1125rpm'
        1400, '20261231_023714_cycle_a_6_m1fix_A497_B1511psi_-1206rpm', '20261231_023929_cycle_a_6_m1rail_A497_B1511psi_-1215rpm'
        };
else
    info = '20261231_024120_speedsweep_parameters.txt';
    runs = {
         600, '20261231_024142_cycle_a_6_auto_A494_B1508psi_-565rpm',  '20261231_024411_cycle_a_6_rail_A494_B1508psi_-565rpm'
         700, '20261231_024153_cycle_a_6_auto_A494_B1508psi_-650rpm',  '20261231_024423_cycle_a_6_rail_A494_B1508psi_-649rpm'
         800, '20261231_024204_cycle_a_6_auto_A494_B1508psi_-739rpm',  '20261231_024436_cycle_a_6_rail_A494_B1508psi_-739rpm'
         900, '20261231_024216_cycle_a_6_auto_A494_B1508psi_-830rpm',  '20261231_024448_cycle_a_6_rail_A494_B1508psi_-828rpm'
        1000, '20261231_024228_cycle_a_6_auto_A494_B1508psi_-919rpm',  '20261231_024500_cycle_a_6_rail_A494_B1508psi_-919rpm'
        1100, '20261231_024239_cycle_a_6_auto_A494_B1508psi_-1007rpm', '20261231_024512_cycle_a_6_rail_A494_B1508psi_-1003rpm'
        1200, '20261231_024251_cycle_a_6_auto_A494_B1508psi_-1094rpm', '20261231_024524_cycle_a_6_rail_A494_B1508psi_-1099rpm'
        1300, '20261231_024302_cycle_a_6_auto_A494_B1508psi_-1188rpm', '20261231_024535_cycle_a_6_rail_A494_B1508psi_-1183rpm'
        1400, '20261231_024314_cycle_a_6_auto_A494_B1508psi_-1282rpm', '20261231_024547_cycle_a_6_rail_A494_B1508psi_-1274rpm'
        1500, '20261231_024325_cycle_a_6_auto_A494_B1508psi_-1370rpm', '20261231_024559_cycle_a_6_rail_A494_B1508psi_-1355rpm'
        };
end
if ~exist(fullfile(folder, info), 'file'), error('Cannot find %s', fullfile(folder, info)); end
end

function v = read_value(file, name)
% One number from the settings file, for example 'rail A'
t = regexp(fileread(file), [name '\s+([-\d.]+)'], 'tokens', 'once');
if isempty(t), error('Cannot find "%s" in %s', name, file); end
v = str2double(t{1});
end

function sw = read_switches(file, pairs, rest)
% Cut one recording into switches, each with t = 0 at its SSV-on command.
% rest = torque reading at rest (N m); NaN: use the reading just before each switch (motor off).
% sw(pair, 1) = up, sw(pair, 2) = down, with .t (s), .p (psi), .rpm, .tq (N m), .tOff (s).
% DATA IMPORT, two files per recording:
%   <file>_data.csv         time (s), pressure (psi), speed (rpm), torque (N m), at 1 kHz
%   <file>_coil_events.csv  time (s), switch number, valve coil, on/off
fprintf('Reading %s_data.csv and _coil_events.csv\n', file);
M = dlmread([file '_data.csv'], ',', 1, 0);                         %#ok<DLMRD>
fid = fopen([file '_coil_events.csv']);
if fid < 0, error('Cannot open %s_coil_events.csv', file); end
C = textscan(fid, '%f %f %s %f', 'Delimiter', ',', 'HeaderLines', 1);
fclose(fid);
tE = C{1};  nr = C{2};  ssv = strncmp(C{3}, 'SSV', 3);  on = C{4} == 1;

for i = 1:numel(pairs)
    for c = 1:2
        n  = 2*pairs(i) - 2 + c;                                    % pair n = switches 2n-1 and 2n
        t0 = tE(find(nr == n & ssv & on, 1));
        if isempty(t0), error('Switch %d is not in %s', n, file); end
        tEnd = tE(find(nr == n + 1, 1));                            % stop before the next switch
        if isempty(tEnd), tEnd = inf; end
        k = M(:,1) >= t0 - 0.095 & M(:,1) < tEnd;
        s.t    = M(k,1) - t0;
        s.p    = M(k,2);
        s.rpm  = -M(k,3);                                           % sensor reads this direction as negative
        r0 = rest;  if isnan(rest), r0 = mean(M(k & M(:,1) < t0, 4)); end
        s.tq   = M(k,4) - r0;                                       % > 0: the oil drives the shaft
        s.tOff = tE(find(nr == n & ssv & ~on & tE > t0, 1)) - t0;
        sw(i,c) = s;                                                %#ok<AGROW>
    end
end
end

function R = numbers(s, sc, map, slowest)
% R = [speed before (rpm), 10-90 % time (ms), energy as measured (J), friction removed (J),
%      oil volume (cm^3), share of the counted time in which the map is extrapolated (%)]
% s = the switch, sc = the same switch of the chamber run (gives the chamber pressure).
% FRICTION is read from the map at every instant, at the speed and chamber pressure of that instant.
before = @(t) t >= -0.090 & t < 0;
p  = movmean(sc.p, 5);
p0 = mean(sc.p(sc.t < 0));
p1 = mean(sc.p(sc.t >= sc.tOff + 0.200 & sc.t <= sc.tOff + 0.450));
x  = (p - p0)/(p1 - p0);                                            % 0 = old rail, 1 = new rail
i1 = find(x > 0.1 & sc.t > 0, 1);  i9 = find(x > 0.9 & sc.t > 0, 1);
n  = movmean(s.rpm, 10);
friction = map(n, interp1(sc.t, p, s.t, 'linear', 'extrap')).*(n > 5);      % zero when the shaft stands still
k  = s.t >= 0 & s.t <= s.tOff + 0.100;                              % counted until 100 ms after SSV off
om = s.rpm*2*pi/60;
m  = s.t >= sc.t(i1) & s.t <= sc.t(i9);
dV = 0.8*trapz(s.t(m), s.rpm(m)/60)/0.8;                            % cm^3: 0.8 cm^3/rev, scaled from 80 to 100 %
R  = [mean(s.rpm(before(s.t))), (sc.t(i9) - sc.t(i1))*1000, trapz(s.t(k), s.tq(k).*om(k)), ...
      trapz(s.t(k), (s.tq(k) + friction(k)).*om(k)), dV, 100*mean(n(k) < slowest)];
end
