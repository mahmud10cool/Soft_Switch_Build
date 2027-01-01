function fig_energy_per_pair
%FIG_ENERGY_PER_PAIR  Energy used by one up-and-down pair of switches, with and without the soft-switch.
%
% The chamber ends every pair as it started, so everything that went in was lost:
%     energy used = energy taken from the rails + energy taken from the shaft
%
%   Shaft   measured: torque times speed, from SSV on to 100 ms after SSV off.
%   Rails   CALCULATED, because flow was not measured. The chamber takes in a volume dV going up
%           and gives it back going down. Only the part that comes from, or goes back to, the OLD
%           rail avoids the pressure difference dP. With x = how far the chamber pressure has come
%           when the PRV lets go of the old rail (read from the data):
%               rails = dP*dV*(1 - x_up - x_down)
%           Direct: x = 0, so dP*dV is lost. Mode 2: x is about 0, so the same is taken, but the
%           shaft gets part of it. Mode 1, ideal: x = 1, so the rails GAIN dP*dV and the shaft pays.
%   dV      from the shaft revolutions, averaged over all switches (setting below).
%
% Not included: electrical energy of the motor (not recorded), friction while the shaft idles
% between switches, and the rail-side line, which every method fills and empties as well.
%
% FRICTION is removed with one friction map for both modes, made from all speeds of both December 31
% sweeps (see "friction_map" at the end; fig_friction_map.m draws it). Below the slowest steady speed,
% about 550 rpm, the map is extrapolated; the printed table shows how much of the counted time that is.
%
% DATA FILES: every speed of both final sweeps, from FINAL_DATA_AND_FIGURES/MODE_1/data and
% FINAL_DATA_AND_FIGURES/MODE_2/data, plus the motor-off pair. The exact names are in
% "recordings" at the end of this script, and each file is printed as it is read.
%
% Stand-alone: put it in NEW BUILD DATA COLLECTION (or in FINAL_DATA_AND_FIGURES) and press Run.
% It saves fig_energy_per_pair.pdf, .eps and .png next to this file.

%% ------------------------------ Settings ------------------------------
pairs     = [2 3];                  % up-and-down pairs used (pair 1 is left out)
volume    = NaN;                    % cm^3 moved in one switch. NaN = average from the shaft revolutions
testVol   = [0.58 0.8 1.05 1.2];    % cm^3, volumes tried in the printed sensitivity table
release   = 0.15;                   % the old rail has let go when the rail side has moved this
                                    % share of dP away from it


speed     = [600 600];              % rpm settings drawn for mode 1 and mode 2
eLim      = [0 12];                 % J
figSize   = [3.5 2.3];              % in, width and height (3.5 = one IEEE column)
fontName  = 'Helvetica';
fontSize  = 8;                      % pt
cDirect   = [0.40 0.40 0.40];       % gray
cMode     = [42 120 214; 235 104 52]/255;       % mode 1 blue, mode 2 orange
cFric     = [168 201 241; 248 192 168]/255;     % the same, lighter: friction
cInk      = [0.15 0.15 0.15];

%% ------------------------------ Read the data ------------------------------
here = fileparts(mfilename('fullpath'));
root = fullfile(here, 'FINAL_DATA_AND_FIGURES');
if ~exist(root, 'dir'), root = here; end
T = [];                             % mode, setting, rpm, shaft J as measured, corrected, from pressure, x, cm^3
[map, slowest] = friction_map(root);                                % reads both sweeps
for mode = 1:2
    [dataDir, info, runs] = recordings(root, mode);                 % folder and file names, see the end
    info = fullfile(dataDir, info);
    rest = read_value(info, 'torque at rest');                      % N m, removed below
    dP(mode) = (read_value(info, 'rail B') - read_value(info, 'rail A'))*6894.76;   %#ok<AGROW> % Pa
    for i = 1:size(runs, 1)
        ch = read_switches(fullfile(dataDir, runs{i,2}), pairs, rest);
        ra = read_switches(fullfile(dataDir, runs{i,3}), pairs, rest);
        T  = [T; mode runs{i,1} one_pair(ch, ra, release, map, slowest)];    %#ok<AGROW>
    end
end
dP = mean(dP);

% Mode 2 with the motor off: the shaft starts at rest, so count what it holds at its fastest
% (also in FINAL_DATA_AND_FIGURES/MODE_2/data; the first is the chamber run, the second the rail-side run)
ch  = read_switches(fullfile(dataDir, '20261231_024752_cycle_a_6_auto_A498_B1512psi_-154rpm_maxonoff'), pairs, NaN);
ra  = read_switches(fullfile(dataDir, '20261231_024824_cycle_a_6_rail_A498_B1512psi_-172rpm_maxonoff'), pairs, NaN);
off = one_pair(ch, ra, release, map, slowest);                      % the same map
E = 0;
for q = 1:numel(ch)                                                 % all up and down switches
    k = ch(q).t >= 0;  P = ch(q).tq.*ch(q).rpm*2*pi/60;
    E = E + trapz(ch(q).t(k), max(movmean(P(k), 5), 0))/numel(pairs);
end
off(2) = E;

%% ------------------------------ Energy balance of one pair ------------------------------
if isnan(volume), volume = mean(T(:,8)); end
direct = dP*volume*1e-6;                                            % J, direct switching
rails  = direct*(1 - T(:,7));                                       % J, T(:,7) = x_up + x_down
used   = [rails - T(:,5), rails - T(:,4)];                          % friction corrected, as measured
usedOff = direct*(1 - off(5)) - off(2);

%% ------------------------------ Draw ------------------------------
row = [find(T(:,1) == 1 & T(:,2) == speed(1)), find(T(:,1) == 2 & T(:,2) == speed(2))];
if numel(row) ~= 2, error('That speed was not recorded.'); end
f = figure('Color', 'w', 'WindowStyle', 'normal', 'Units', 'inches', 'Position', [1 1 figSize], ...
    'PaperUnits', 'inches', 'PaperSize', figSize, 'PaperPosition', [0 0 figSize]);
if exist('theme') > 0, try, theme(f, 'light'); catch, end, end      %#ok<EXIST> % ignore dark mode
font = {'FontName', fontName, 'FontSize', fontSize};
h  = figSize(2) - 0.68;  w = figSize(1) - 0.54;
ax = axes('Parent', f, 'Units', 'inches', 'Position', [0.44 0.42 w h]);
hold(ax, 'on');
plot(ax, [0.4 4.6], direct*[1 1], '--', 'Color', cDirect, 'LineWidth', 0.6);
box = @(x, y0, y1, face, edge) patch(x + 0.3*[-1 1 1 -1], [y0 y0 y1 y1], face, 'Parent', ax, 'EdgeColor', edge, 'LineWidth', 0.8);
box(1, 0, direct, cDirect, 'none');
for i = 1:2
    box(i+1, 0, used(row(i),1), cMode(i,:), 'none');
    box(i+1, used(row(i),1) + 0.06, used(row(i),2), cFric(i,:), 'none');    % small gap between the parts
    text(i+1, used(row(i),1)/2, sprintf('%.1f', used(row(i),1)), 'Parent', ax, font{:}, 'Color', 'w', 'HorizontalAlignment', 'center');
end
box(4, 0, usedOff, [1 1 1], cMode(2,:));                            % friction not separated
top = [direct used(row,2)' usedOff];
for i = 1:4
    text(i, top(i) + 0.55, sprintf('%.1f', top(i)), 'Parent', ax, font{:}, 'Color', cInk, 'HorizontalAlignment', 'center');
end
names = {'Direct', '', ''; 'Mode 1', '%d rpm', ''; 'Mode 2', '%d rpm', ''; 'Mode 2', 'motor off', ''};
for i = 1:4
    t2 = names{i,2};  if i == 2 || i == 3, t2 = sprintf(t2, speed(i-1)); end
    text((i - 0.4)/4.2*w, -0.13, names{i,1}, 'Parent', ax, 'Units', 'inches', font{:}, 'Color', cInk, 'HorizontalAlignment', 'center');
    text((i - 0.4)/4.2*w, -0.27, t2, 'Parent', ax, 'Units', 'inches', font{:}, 'Color', cInk, 'HorizontalAlignment', 'center');
end
set(ax, font{:}, 'Box', 'off', 'TickDir', 'out', 'LineWidth', 0.5, 'TickLength', [0.01 0.01], ...
    'XColor', cInk, 'YColor', cInk, 'YGrid', 'on', 'GridColor', [0.8 0.8 0.8], 'GridAlpha', 0.6, ...
    'XLim', [0.4 4.6], 'YLim', eLim, 'XTick', [], 'YTick', eLim(1):2:eLim(2));
ylabel(ax, 'Energy used (J/pair)', font{:}, 'Units', 'inches', 'Position', [-0.30 h/2 0]);

a = axes('Parent', f, 'Units', 'inches', 'Position', [0 figSize(2)-0.20 figSize(1) 0.18]);     % legend
hold(a, 'on');
key = @(x, face) patch(x + [0 0.1 0.1 0], [-0.5 -0.5 0.5 0.5], face, 'Parent', a, 'EdgeColor', 'none');
key(0.50, cMode(1,:));  key(0.61, cMode(2,:));  key(2.05, cFric(1,:));  key(2.16, cFric(2,:));
text(0.76, 0, 'Friction removed', 'Parent', a, font{:}, 'Color', cInk);
text(2.31, 0, 'Friction', 'Parent', a, font{:}, 'Color', cInk);
set(a, 'XLim', [0 figSize(1)], 'YLim', [-1 1], 'Visible', 'off');

%% ------------------------------ Save ------------------------------
out = fullfile(here, 'fig_energy_per_pair');
vec = {'-vector'};  if exist('OCTAVE_VERSION', 'builtin'), vec = {}; end   % needs R2021b or newer
print(f, [out '.pdf'], '-dpdf', vec{:});
print(f, [out '.eps'], '-depsc', '-loose', vec{:});
print(f, [out '.png'], '-dpng', '-r300');

%% ------------------------------ Numbers, all in J per up-and-down pair ------------------------------
% shaft > 0: the oil gave energy to the shaft.  corrected: friction removed with the map.
% from pressure: a check on the correction, from the pressure difference and the pump displacement
fprintf('Oil moved per switch: %.2f cm^3.  Direct switching uses %.1f J per pair (calculated).\n\n', volume, direct);
fprintf('                 ------- shaft, J --------   old rail      rails   -- energy used, J --   map\n');
fprintf('mode setting  rpm  measured corrected pressure  x_up+x_down   J     corrected  measured   extrapolated\n');
fprintf('%4d %6d %5.0f %8.1f %9.1f %8.1f %10.2f %9.1f %9.1f %9.1f %8.0f %%\n', [T(:,1:7) rails used T(:,9)]');
fprintf('   2    off     0 %8.1f         - %8.1f %10.2f %9.1f         - %9.1f  (shaft energy at top speed)\n', ...
    off(2), off(4), off(5), direct*(1 - off(5)), usedOff);
fprintf('   2    off       friction removed with the map: %.1f J at the shaft, but almost all of it is extrapolated, so it is not drawn\n', off(3));
fprintf('\nIf the oil volume were different (energy used, J per pair: corrected / as measured)\n');
fprintf('%8s %8s %18s %18s %14s\n', 'cm^3', 'direct', 'mode 1, slowest', 'mode 2, slowest', 'motor off');
i1 = find(T(:,1) == 1, 1);  i2 = find(T(:,1) == 2, 1);
for v = testVol
    e = dP*v*1e-6;
    fprintf('%8.2f %8.1f %9.1f / %5.1f %9.1f / %5.1f %14.1f\n', v, e, e*(1-T(i1,7)) - T(i1,[5 4]), ...
        e*(1-T(i2,7)) - T(i2,[5 4]), e*(1-off(5)) - off(2));
end

% Does mode 1 remove the throttling of the chamber? This uses pressure only, not the oil volume.
% The loss of a sudden pressure step grows with its square, so a step of 20 % costs 4 %.
fprintf('\nMode 1, pressure still to go when the new rail connects, and the largest pressure error after that\n');
fprintf('setting        to go   error after   loss of that error (direct switching = 100 %%)\n');
[dataDir, ~, runs] = recordings(root, 1);
way = {'up', 'down'};
for i = 1:size(runs, 1)
    ch = read_switches(fullfile(dataDir, runs{i,2}), pairs, 0);
    ra = read_switches(fullfile(dataDir, runs{i,3}), pairs, 0);
    for c = 1:2
        g = zeros(numel(pairs), 2);
        for q = 1:numel(pairs)
            x  = progress(ch(q,c));  y = progress(ra(q,c));  tr = ra(q,c).t;  tc = ch(q,c).t;
            tn = tr(find(y > 0.5 & tr > 0.03, 1));                  % the new rail connects
            g(q,:) = [1 - interp1(tc, x, tn), max(abs(x(tc > tn & tc < ch(q,c).tOff + 0.2) - 1))];
        end
        fprintf('%5d %-5s %8.0f %% %9.0f %% %12.1f %%\n', runs{i,1}, way{c}, mean(g,1)*100, mean(g(:,2).^2)*100);
    end
end
end

% ==========================================================================
function R = one_pair(ch, ra, release, map, slowest)
% R = [rpm before, shaft J as measured, friction removed, from pressure, x_up + x_down,
%      cm^3 per switch, % of the counted time in which the friction map is extrapolated]
% Energies and x are summed over one up and one down switch, and averaged over the pairs.
R = zeros(1, 7);  n = size(ch, 1);
for q = 1:n
    for c = 1:2
        a = numbers(ch(q,c), ch(q,c), map, slowest);  b = numbers(ra(q,c), ch(q,c), map, slowest);     % speed and torque repeat
        m = (a + b)/2;
        x = progress(ch(q,c));  y = progress(ra(q,c));
        tc = ch(q,c).t;  tr = ra(q,c).t;
        i  = find(abs(y) > release & tr > 0.03, 1);                         % the old rail lets go
        xr = min(max(interp1(tc, x, tr(i)), 0), 1);
        % Pressure difference across the pump times its flow, while the SSV passes oil (the valve
        % answers about 55 ms after each command)
        pr = interp1(tr, movmean(ra(q,c).p, 3), tc, 'linear', 'extrap');
        dp = (pr - movmean(ch(q,c).p, 3))*6894.76*(3 - 2*c);                % sign: up +, down -
        k  = tc > 0.04 & tc < ch(q,c).tOff + 0.06;
        Ep = trapz(tc(k), dp(k)*0.8e-6.*ch(q,c).rpm(k)/60);
        R  = R + [m(1)/2, m(3), m(4), Ep, xr, a(5)/2, m(6)/2]/n;
    end
end
end

function x = progress(s)
% 0 = old rail, 1 = new rail
p0 = mean(s.p(s.t < 0));  p1 = mean(s.p(s.t >= s.tOff + 0.200 & s.t <= s.tOff + 0.450));
x  = (movmean(s.p, 5) - p0)/(p1 - p0);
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
