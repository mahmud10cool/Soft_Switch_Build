function fig_friction_map
%FIG_FRICTION_MAP  Friction map of the pump/motor, one map for both modes.
%
% It uses only the final December 31 data, the mode 1 and mode 2 sweeps together, and gives the
% friction torque as a function of shaft speed and pressure:
%   1. Measured points: before each switch and after it, the SSV is centered, so there is no pressure
%      difference across the pump/motor and all the torque the sensor reads is friction. This gives
%      points at about 550 to 1400 rpm, at the low rail and at the high rail.
%   2. One curve per rail:  friction = a + b*sqrt(speed), fitted to the points.
%   3. Between the two rails the map is a straight line in pressure.
% The energy scripts (sample case, recovery, per pair, comparison) contain the same function,
% "friction_map", and use this same map for both modes.
%
% SIGN: torque is reversed when it is read, as in fig_sample_case.m: negative = the oil drives the
% shaft (energy recovered), positive = the shaft spends energy. So friction is simply the steady torque.
%
% LIMITS: only two pressures were measured, never with a pressure difference across the pump/motor,
% and nothing steady below about 550 rpm (dashed lines: extrapolated).
%
% DATA FILES: every speed of both final sweeps, from FINAL_DATA_AND_FIGURES/MODE_1/data and
% FINAL_DATA_AND_FIGURES/MODE_2/data. Each speed has a chamber run and a rail-side run, and both are
% used. The exact names are in "recordings" at the end, and each file is printed as it is read.
%
% Put this file in NEW BUILD DATA COLLECTION (or in FINAL_DATA_AND_FIGURES) and press Run.
% It saves fig_friction_map.pdf, .eps and .png next to this file.

%% ------------------------------ Settings ------------------------------
style     = 'curves';               % 'curves'  = friction against speed, one curve per rail
                                    % 'surface' = 3-D: speed, pressure and friction
rpmLim    = [0 1500];               % speed axis
tqLim     = [0 0.5];                % friction axis, N m
figSize   = [3.5 2.2];              % in, width and height (3.5 = one IEEE column). Surface: try [3.5 2.8]
fontName  = 'Helvetica';
fontSize  = 8;                      % pt
lineWidth = 1.0;                    % pt
cRail     = [42 120 214; 235 104 52]/255;       % low rail, high rail
cInk      = [0.15 0.15 0.15];

%% ------------------------------ Import the data and make the map -------------------------------
here = fileparts(mfilename('fullpath'));
root = fullfile(here, 'FINAL_DATA_AND_FIGURES');
if ~exist(root, 'dir'), root = here; end                            % also works inside that folder
[map, slowest, S, ab, psi] = friction_map(root);
MPa = 0.00689476;                                                   % recordings are in psi

%% ------------------------------ Draw ------------------------------
f = figure('Color', 'w', 'WindowStyle', 'normal', 'Units', 'inches', 'Position', [1 1 figSize], ...
    'PaperUnits', 'inches', 'PaperSize', figSize, 'PaperPosition', [0 0 figSize]);
if exist('theme') > 0, try, theme(f, 'light'); catch, end, end      %#ok<EXIST> % ignore dark mode
font = {'FontName', fontName, 'FontSize', fontSize};
if strcmp(style, 'surface')
    ax = axes('Parent', f, 'Units', 'inches', 'Position', [0.62 0.50 figSize(1)-1.10 figSize(2)-0.62]);
    hold(ax, 'on');
    [n, p] = meshgrid(linspace(slowest, max(S(:,2)), 25), linspace(psi(1), psi(2), 12));
    surf(ax, n, p*MPa, map(n, p), 'EdgeColor', 'none', 'FaceAlpha', 0.8);
    plot3(ax, S(:,2), reshape(psi(S(:,1)), [], 1)*MPa, S(:,3), '.', 'Color', cInk, 'MarkerSize', 5);
    view(ax, -35, 25);  grid(ax, 'on');  set(ax, 'ZLim', tqLim, 'XTick', rpmLim(1):500:rpmLim(2));
    xlabel(ax, 'Speed (rpm)', font{:});  ylabel(ax, 'Pressure (MPa)', font{:});  zlabel(ax, 'Friction (N m)', font{:});
else
    ax = axes('Parent', f, 'Units', 'inches', 'Position', [0.46 0.38 figSize(1)-0.62 figSize(2)-0.48]);
    hold(ax, 'on');
    for r = 1:2                                                     % 1 = low rail, 2 = high rail
        k = S(:,1) == r;
        n = linspace(0, rpmLim(2), 200);                            % dashed: outside the measured speeds
        plot(ax, n, map(n, psi(r)), '--', 'Color', cRail(r,:), 'LineWidth', 0.6);
        n = linspace(min(S(k,2)), max(S(k,2)), 100);
        plot(ax, n, map(n, psi(r)), '-', 'Color', cRail(r,:), 'LineWidth', lineWidth);
        for set0 = unique(S(:,4))'                                  % one marker per speed setting, both modes together
            k = S(:,1) == r & S(:,4) == set0;                       % marker = average, bar = lowest to highest
            plot(ax, mean(S(k,2))*[1 1], [min(S(k,3)) max(S(k,3))], '-', 'Color', cRail(r,:), 'LineWidth', 0.5);
            H(r) = plot(ax, mean(S(k,2)), mean(S(k,3)), 'o', 'Color', cRail(r,:), ...
                'MarkerFaceColor', cRail(r,:), 'MarkerSize', 3);    %#ok<AGROW>
        end
    end
    set(ax, 'YLim', tqLim, 'YGrid', 'on', 'XTick', rpmLim(1):300:rpmLim(2));
    xlabel(ax, 'Shaft speed (rpm)', font{:});
    ylabel(ax, 'Friction torque (N m)', font{:});
    legend(ax, H([2 1]), {sprintf('%.1f MPa', psi(2)*MPa), sprintf('%.1f MPa', psi(1)*MPa)}, ...
        'Location', 'southeast', 'Box', 'off', font{:});
end
set(ax, font{:}, 'Box', 'off', 'TickDir', 'out', 'LineWidth', 0.5, 'TickLength', [0.01 0.01], ...
    'XColor', cInk, 'YColor', cInk, 'GridColor', [0.8 0.8 0.8], 'GridAlpha', 0.6, 'XLim', rpmLim);

%% ------------------------------ Save ------------------------------
out = fullfile(here, 'fig_friction_map');
vec = {'-vector'};  if exist('OCTAVE_VERSION', 'builtin'), vec = {}; end   % needs R2021b or newer
print(f, [out '.pdf'], '-dpdf', vec{:});
print(f, [out '.eps'], '-depsc', '-loose', vec{:});
print(f, [out '.png'], '-dpng', '-r300');

%% ------------------------------ Numbers for the text ------------------------------
fprintf('\nFriction torque in N m, n = shaft speed in rpm\n');
for r = 1:2
    k = S(:,1) == r;  n = S(k,2);
    e = S(k,3) - (ab(1,r) + ab(2,r)*sqrt(n));
    fprintf('%4.1f MPa: %.3f + %.5f*sqrt(n), from %d points at %.0f to %.0f rpm, typical error %.3f N m\n', ...
        psi(r)*MPa, ab(1,r), ab(2,r), nnz(k), min(n), max(n), sqrt(mean(e.^2)));
end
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
                    S = [S; c,     mean(s.rpm(before)),  mean(s.tq(before)), runs{i,1}
                            3 - c, mean(s.rpm(after)),   mean(s.tq(after)),  runs{i,1}];     %#ok<AGROW>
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
        % SIGNS: BOTH the speed and the torque are reversed. The speed sensor reads the running
        % direction as negative, so the minus makes the speed positive. The torque sensor reads
        % positive when the oil drives the shaft; the minus makes that NEGATIVE, so torque, power
        % and energy are all negative when energy is recovered. Friction is then positive.
        s.rpm  = -M(k,3);
        r0 = rest;  if isnan(rest), r0 = mean(M(k & M(:,1) < t0, 4)); end
        s.tq   = -(M(k,4) - r0);                                    % < 0: the oil drives the shaft
        s.tOff = tE(find(nr == n & ssv & ~on & tE > t0, 1)) - t0;
        sw(i,c) = s;                                                %#ok<AGROW>
    end
end
end
