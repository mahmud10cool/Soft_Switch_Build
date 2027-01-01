function fig_energy_recovery
%FIG_ENERGY_RECOVERY  Energy recovery against shaft speed, mode 1 and mode 2, friction removed.
%
% Two ways to draw it (setting "quantity"):
%   'shaft'   Energy from the oil to the shaft, MEASURED (torque times speed, friction removed).
%             Mode 2: positive = energy recovered from the oil.
%             Mode 1: negative = the shaft GIVES energy to the oil. That is how mode 1 works: it
%             pays at the shaft to avoid the throttling loss, so it recovers nothing at the shaft.
%   'saved'   Energy saved against direct switching, for both modes. PARTLY CALCULATED: it needs
%             the oil volume, because flow was not measured (see fig_energy_per_pair.m).
% All energies are for one up switch plus one down switch.
%
% DATA FILES: every speed of both final sweeps, from FINAL_DATA_AND_FIGURES/MODE_1/data and
% FINAL_DATA_AND_FIGURES/MODE_2/data. Each speed has a chamber run and a rail-side run. The exact
% file names are in "recordings" at the end of this script, and each file is printed as it is read.
%
% Put this file in NEW BUILD DATA COLLECTION (or in FINAL_DATA_AND_FIGURES) and press Run.
% It saves fig_energy_recovery.pdf, .eps and .png next to this file.

%% ------------------------------ Settings ------------------------------
quantity     = 'shaft';             % 'shaft' or 'saved' (explained above)
showMeasured = false;               % true: also draw the values before friction is removed (dashed)
pairs        = [2 3];               % up-and-down pairs used (pair 1 is left out)
volume       = NaN;                 % cm^3 moved in one switch, only for 'saved'.
                                    % NaN = average from the shaft revolutions
release      = 0.15;                % only for 'saved': the old rail has let go when the rail side
                                    % has moved this share of the pressure difference away from it
rpmLim    = [400 1500];             % speed axis
eLim      = [];                     % J, for example [-12 8].       [] = chosen to fit the data

figSize   = [3.5 2.4];              % in, width and height (3.5 = one IEEE column)
fontName  = 'Helvetica';
fontSize  = 8;                      % pt
lineWidth = 1.0;                    % pt
cMode     = [42 120 214; 235 104 52]/255;       % mode 1 blue, mode 2 orange
cInk      = [0.15 0.15 0.15];

%% ------------------------------ Import the data ------------------------------
here = fileparts(mfilename('fullpath'));
root = fullfile(here, 'FINAL_DATA_AND_FIGURES');
if ~exist(root, 'dir'), root = here; end                            % also works inside that folder
T = [];                             % mode, setting, pair, then the columns of one_pair
for mode = 1:2
    [folder, info, runs] = recordings(root, mode);                  % folder and file names
    info = fullfile(folder, info);
    rest = read_value(info, 'torque at rest');                      % N m, sensor reading at standstill
    dP(mode) = (read_value(info, 'rail B') - read_value(info, 'rail A'))*6894.76;   %#ok<AGROW> % Pa
    for i = 1:size(runs, 1)
        ch = read_switches(fullfile(folder, runs{i,2}), pairs, rest);               % chamber run
        ra = read_switches(fullfile(folder, runs{i,3}), pairs, rest);               % rail-side run
        for q = 1:numel(pairs)
            T = [T; mode runs{i,1} q one_pair(ch(q,:), ra(q,:), release)];          %#ok<AGROW>
        end
    end
end

%% ------------------------------ Energy of every pair ------------------------------
E = T(:,[6 5]);                                                     % J to the shaft: friction removed, as measured
if strcmp(quantity, 'saved')                                        % direct - (rails - shaft)
    if isnan(volume), volume = mean(T(:,9)); end
    E = E + mean(dP)*volume*1e-6*[T(:,8) T(:,8)];
end
G = unique(T(:,1:2), 'rows');  N = size(G, 1);
rpm = zeros(N, 1);  m = zeros(N, 2);  lo = rpm;  hi = rpm;
for g = 1:N
    k = T(:,1) == G(g,1) & T(:,2) == G(g,2);
    rpm(g) = mean(T(k,4));  m(g,:) = mean(E(k,:), 1);  lo(g) = min(E(k,1));  hi(g) = max(E(k,1));
end

%% ------------------------------ Draw ------------------------------
f = figure('Color', 'w', 'WindowStyle', 'normal', 'Units', 'inches', 'Position', [1 1 figSize], ...
    'PaperUnits', 'inches', 'PaperSize', figSize, 'PaperPosition', [0 0 figSize]);
if exist('theme') > 0, try, theme(f, 'light'); catch, end, end      %#ok<EXIST> % ignore dark mode
font = {'FontName', fontName, 'FontSize', fontSize};
h  = figSize(2) - 0.48;  w = figSize(1) - 0.62;
ax = axes('Parent', f, 'Units', 'inches', 'Position', [0.48 0.38 w h]);
hold(ax, 'on');
if isempty(eLim)
    v = [lo; hi];  if showMeasured, v = [v; m(:,2)]; end
    eLim = [2*floor(min(v)/2) - 2, 2*ceil(max(v)/2) + 2];
end
plot(ax, rpmLim, [0 0], '-', 'Color', [0.4 0.4 0.4], 'LineWidth', 0.7);
for mode = 1:2
    k = find(G(:,1) == mode);
    for i = k', plot(ax, rpm(i)*[1 1], [lo(i) hi(i)], '-', 'Color', cMode(mode,:), 'LineWidth', 0.5); end    % lowest to highest
    H(mode) = plot(ax, rpm(k), m(k,1), '-o', 'Color', cMode(mode,:), 'MarkerFaceColor', cMode(mode,:), ...
        'MarkerSize', 3.5, 'LineWidth', lineWidth);                 %#ok<AGROW>
    if showMeasured, plot(ax, rpm(k), m(k,2), '--', 'Color', cMode(mode,:), 'LineWidth', lineWidth); end
end
set(ax, font{:}, 'Box', 'off', 'TickDir', 'out', 'LineWidth', 0.5, 'TickLength', [0.01 0.01], ...
    'XColor', cInk, 'YColor', cInk, 'YGrid', 'on', 'GridColor', [0.8 0.8 0.8], 'GridAlpha', 0.6, ...
    'XLim', rpmLim, 'YLim', eLim, 'XTick', rpmLim(1):200:rpmLim(2));
xlabel(ax, 'Shaft speed before the switch (rpm)', font{:});
if strcmp(quantity, 'saved')
    yName = 'Energy saved (J/pair)';   words = {'Better than direct', 'Worse than direct'};
else
    yName = 'Oil to shaft (J/pair)';   words = {'Recovered from the oil', 'Given to the oil'};
end
ylabel(ax, yName, font{:}, 'Units', 'inches', 'Position', [-0.34 h/2 0]);
text(rpmLim(1) + 15, 0.05*diff(eLim), words{1}, 'Parent', ax, font{:}, 'Color', cInk);
text(rpmLim(1) + 15, -0.05*diff(eLim), words{2}, 'Parent', ax, font{:}, 'Color', cInk);
legend(ax, H, {'Mode 1', 'Mode 2'}, 'Location', 'northeast', 'Box', 'off', font{:});

%% ------------------------------ Save ------------------------------
out = fullfile(here, 'fig_energy_recovery');
vec = {'-vector'};  if exist('OCTAVE_VERSION', 'builtin'), vec = {}; end   % needs R2021b or newer
print(f, [out '.pdf'], '-dpdf', vec{:});
print(f, [out '.eps'], '-depsc', '-loose', vec{:});
print(f, [out '.png'], '-dpng', '-r300');

%% ------------------------------ Numbers for the text ------------------------------
fprintf('\n%s, J per up-and-down pair\n', yName);
if strcmp(quantity, 'saved'), fprintf('Calculated with %.2f cm^3 of oil per switch\n', volume); end
fprintf('mode  setting  measured rpm   friction removed (lowest to highest)   as measured\n');
for g = 1:N
    fprintf('%4d %8d %13.0f %14.1f (%.1f to %.1f) %20.1f\n', G(g,:), rpm(g), m(g,1), lo(g), hi(g), m(g,2));
end
end

% ==========================================================================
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

function R = one_pair(ch, ra, release)
% R = [rpm before, shaft J as measured, corrected, from pressure, x_up + x_down, cm^3 per switch]
% Energies and x are summed over one up and one down switch, and averaged over the pairs.
R = zeros(1, 6);  n = size(ch, 1);
for q = 1:n
    for c = 1:2
        a = numbers(ch(q,c), ch(q,c));  b = numbers(ra(q,c), ch(q,c));      % speed and torque repeat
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
        R  = R + [m(1)/2, m(3), m(4), Ep, xr, a(5)/2]/n;
    end
end
end

function x = progress(s)
% 0 = old rail, 1 = new rail
p0 = mean(s.p(s.t < 0));  p1 = mean(s.p(s.t >= s.tOff + 0.200 & s.t <= s.tOff + 0.450));
x  = (movmean(s.p, 5) - p0)/(p1 - p0);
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

function R = numbers(s, sc)
% R = [speed before (rpm), 10-90 % time (ms), energy as measured (J), corrected (J), oil volume (cm^3)]
% s = the switch, sc = the same switch of the chamber run (gives the progress of the pressure).
% FRICTION: the torque that keeps the shaft turning with no pressure difference, measured in the
% 90 ms before the switch and 200 to 450 ms after the SSV-off command. In between it follows the
% chamber pressure.
before = @(t) t >= -0.090 & t < 0;
after  = @(t) t >= s.tOff + 0.200 & t <= s.tOff + 0.450;
p  = movmean(sc.p, 5);
p0 = mean(sc.p(sc.t < 0));
p1 = mean(sc.p(sc.t >= sc.tOff + 0.200 & sc.t <= sc.tOff + 0.450));
x  = (p - p0)/(p1 - p0);                                            % 0 = old rail, 1 = new rail
i1 = find(x > 0.1 & sc.t > 0, 1);  i9 = find(x > 0.9 & sc.t > 0, 1);
f0 = mean(s.tq(before(s.t)));  f1 = mean(s.tq(after(s.t)));
fric = f0 + (f1 - f0)*min(max(interp1(sc.t, x, s.t, 'linear', 'extrap'), 0), 1);
k  = s.t >= 0 & s.t <= s.tOff + 0.100;                              % counted until 100 ms after SSV off
om = s.rpm*2*pi/60;
m  = s.t >= sc.t(i1) & s.t <= sc.t(i9);
dV = 0.8*trapz(s.t(m), s.rpm(m)/60)/0.8;                            % cm^3: 0.8 cm^3/rev, scaled from 80 to 100 %
R  = [mean(s.rpm(before(s.t))), (sc.t(i9) - sc.t(i1))*1000, ...
      trapz(s.t(k), s.tq(k).*om(k)), trapz(s.t(k), (s.tq(k) - fric(k)).*om(k)), dV];
end
