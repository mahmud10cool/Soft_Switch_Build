function fig_mode1_speeds
%FIG_MODE1_SPEEDS  Mode 1 (precompression and decompression) at a few shaft speeds, electric motor on.
%
% Stand-alone: this file needs no other file except the recordings.
% Put it in NEW BUILD DATA COLLECTION (or in FINAL_DATA_AND_FIGURES) and press Run.
% It saves fig_mode1_speeds.pdf, .eps and .png next to this file.

%% ------------------------------ Settings ------------------------------
speeds     = [600 1000 1400];       % rpm settings to draw, 1 to 3 of 600:100:1400
pairs      = [2 3];                 % up-and-down pairs averaged (pair 1 is left out)

units      = 'MPa';                 % 'MPa' or 'psi'
tShow      = [-50 400];             % ms, time shown around the SSV-on command
railLim    = [0 20];                % rail-side pressure axis, in MPa (converted if 'psi')
chamLim    = [0 12];                % chamber pressure axis, in MPa (converted if 'psi')
rpmLim     = [0 1400];              % speed axis
tqLim      = [-2.5 0];              % torque axis, N m
smoothP    = 5;                     % ms, moving mean on pressure (drawing only)
smoothW    = 10;                    % ms, moving mean on speed and torque (drawing only)

figSize    = [3.5 4.2];             % in, width and height (3.5 = one IEEE column)
fontName   = 'Helvetica';
fontSize   = 8;                     % pt
lineWidth  = 1.0;                   % pt
cSpeed     = [134 182 239; 42 120 214; 13 54 107]/255;      % slow to fast, light to dark
cInk       = [0.15 0.15 0.15];

%% ------------------------------ Read the data ------------------------------
here    = fileparts(mfilename('fullpath'));
dataDir = fullfile(here, 'FINAL_DATA_AND_FIGURES', 'MODE_1', 'data');
if ~exist(dataDir, 'dir'), dataDir = fullfile(here, 'MODE_1', 'data'); end
if ~exist(dataDir, 'dir'), error('Put this file in NEW BUILD DATA COLLECTION or in FINAL_DATA_AND_FIGURES.'); end
if numel(speeds) > size(cSpeed, 1), error('At most %d speeds.', size(cSpeed, 1)); end

d = dir(fullfile(dataDir, '*_parameters.txt'));                     % lists the files of each speed
if isempty(d), error('No *_parameters.txt in %s', dataDir); end
n   = sort({d.name});
txt = fileread(fullfile(dataDir, n{end}));
rest = str2double(regexp(txt, 'torque at rest\s+([-\d.]+)', 'tokens', 'once'));     % N m, removed below
ch = cell(1, numel(speeds));  ra = ch;
for i = 1:numel(speeds)
    t = regexp(txt, sprintf('\\s%d rpm  chamber: (\\S+)\\.mat\\s+rail:\\s+(\\S+)\\.mat', speeds(i)), 'tokens', 'once');
    if isempty(t), error('There is no chamber and rail pair at %d rpm.', speeds(i)); end
    ch{i} = read_switches(fullfile(dataDir, t{1}), pairs, rest);
    ra{i} = read_switches(fullfile(dataDir, t{2}), pairs, rest);
end

%% ------------------------------ Draw ------------------------------
toUnit = 1;
if strcmp(units, 'MPa'), toUnit = 0.00689476;
else, railLim = round(railLim/0.00689476/100)*100;  chamLim = round(chamLim/0.00689476/100)*100; end

f = figure('Color', 'w', 'WindowStyle', 'normal', 'Units', 'inches', 'Position', [1 1 figSize], ...
    'PaperUnits', 'inches', 'PaperSize', figSize, 'PaperPosition', [0 0 figSize]);
if exist('theme') > 0, try, theme(f, 'light'); catch, end, end      %#ok<EXIST> % ignore dark mode

left = 0.54;  right = 0.14;  bottom = 0.38;  top = 0.42;  gapX = 0.14;  gapY = 0.12;   % in
w = (figSize(1) - left - right - gapX)/2;  h = (figSize(2) - bottom - top - 3*gapY)/4;
yNames = {['Rail side (' units ')'], ['Chamber (' units ')'], 'Speed (rpm)', 'Torque (N m)'};
yLims  = {railLim, chamLim, rpmLim, tqLim};
heads  = {'Up: rail A to B', 'Down: rail B to A'};
font   = {'FontName', fontName, 'FontSize', fontSize};
tms    = (tShow(1):tShow(2))';                                      % 1 ms grid

for c = 1:2                                                         % 1 = up, 2 = down
    for r = 1:4                                                     % rail, chamber, speed, torque
        ax = axes('Parent', f, 'Units', 'inches', ...
            'Position', [left + (c-1)*(w+gapX), bottom + (4-r)*(h+gapY), w, h]);
        hold(ax, 'on');
        plot(ax, [0 0], yLims{r}, ':', 'Color', [0.5 0.5 0.5], 'LineWidth', 0.5);   % SSV on
        for i = 1:numel(speeds)
            switch r
                case 1, y = toUnit*mean_curve(ra{i}(:,c), 'p', tms, smoothP);
                case 2, y = toUnit*mean_curve(ch{i}(:,c), 'p', tms, smoothP);
                case 3, y = mean_curve(ch{i}(:,c), 'rpm', tms, smoothW);
                case 4, y = mean_curve(ch{i}(:,c), 'tq',  tms, smoothW);
            end
            plot(ax, tms, y, 'Color', cSpeed(i,:), 'LineWidth', lineWidth);
        end
        set(ax, font{:}, 'Box', 'off', 'TickDir', 'out', 'LineWidth', 0.5, 'TickLength', [0.015 0.015], ...
            'XColor', cInk, 'YColor', cInk, 'YGrid', 'on', 'GridColor', [0.8 0.8 0.8], 'GridAlpha', 0.6, ...
            'XLim', tShow, 'XTick', 0:100:tShow(2), 'YLim', yLims{r});
        if strcmp(units, 'MPa') && r <= 2, set(ax, 'YTick', yLims{r}(1):4:yLims{r}(2)); end
        if r == 3, set(ax, 'YTick', rpmLim(1):500:rpmLim(2)); end
        if r < 4, set(ax, 'XTickLabel', []); else, xlabel(ax, 'Time after SSV on (ms)', font{:}); end
        if r == 1
            text(w/2, h + 0.05, heads{c}, 'Parent', ax, 'Units', 'inches', font{:}, 'Color', cInk, ...
                'HorizontalAlignment', 'center', 'VerticalAlignment', 'baseline');
        end
        if c == 1, ylabel(ax, yNames{r}, font{:}, 'Units', 'inches', 'Position', [-0.38 h/2 0]);
        else, set(ax, 'YTickLabel', []); end
    end
end

% Legend, centred on top
a = axes('Parent', f, 'Units', 'inches', 'Position', [0 figSize(2)-0.18 figSize(1) 0.16]);
hold(a, 'on');  x = figSize(1)/2 - 0.45*numel(speeds) + 0.05;
for i = 1:numel(speeds)
    plot(a, x + [0 0.16], [0 0], 'Color', cSpeed(i,:), 'LineWidth', 1.5);
    text(x + 0.20, 0, sprintf('%d rpm', speeds(i)), 'Parent', a, font{:}, 'Color', cInk);
    x = x + 0.90;
end
set(a, 'XLim', [0 figSize(1)], 'YLim', [-1 1], 'Visible', 'off');

%% ------------------------------ Save ------------------------------
out = fullfile(here, 'fig_mode1_speeds');
vec = {'-vector'};  if exist('OCTAVE_VERSION', 'builtin'), vec = {}; end   % needs R2021b or newer
print(f, [out '.pdf'], '-dpdf', vec{:});
print(f, [out '.eps'], '-depsc', '-loose', vec{:});
print(f, [out '.png'], '-dpng', '-r300');

%% ------------------------------ Numbers for the text ------------------------------
% Energy from the oil to the shaft, per switch. Negative = the shaft gives energy to the oil,
% which is what mode 1 is meant to do.
%   as measured   only the torque reading at rest is removed
%   corrected     friction removed with the friction map of both sweeps (see friction_map below)
[map, slowest] = friction_map(fileparts(fileparts(dataDir)));        % reads both sweeps
way = {'up', 'down'};
fprintf('%8s %-5s %10s %10s %14s %12s\n', 'setting', '', 'measured', '10-90 %', 'as measured', 'corrected');
for i = 1:numel(speeds)
    for c = 1:2
        R = zeros(0, 6);
        for q = 1:numel(pairs)                                      % speed and torque repeat in the rail run
            R = [R; numbers(ch{i}(q,c), ch{i}(q,c), map, slowest)
                 numbers(ra{i}(q,c), ch{i}(q,c), map, slowest)];    %#ok<AGROW>
        end
        R = mean(R, 1);
        fprintf('%8d %-5s %6.0f rpm %7.0f ms %12.2f J %10.2f J\n', speeds(i), way{c}, R(1:4));
    end
end
end

% ==========================================================================
function y = mean_curve(sw, field, tms, smooth)
% Smooth each repeated switch, then average them on the common time grid (1 kHz data)
Y = zeros(numel(tms), numel(sw));
for i = 1:numel(sw)
    Y(:,i) = interp1(sw(i).t, movmean(sw(i).(field), smooth), tms/1000);
end
y = mean(Y, 2);
end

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
