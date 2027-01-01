function fig_sample_case
%FIG_SAMPLE_CASE  An up and a down switch: pressure, speed, torque, shaft power and energy recovered.
% Torque, power and energy are drawn as measured and with friction removed.
%
% WHY remove friction: the pump/motor needs torque to turn even when it does no hydraulic work.
% That friction hides the energy the oil gives to the shaft.
%
% HOW it is removed:
%   1. Before the switch and again after it, the SSV is centered, so there is no pressure difference
%      across the pump/motor. All the torque the sensor reads then is friction. Both are averaged.
%   2. Friction differs between the two rails. During the switch it goes from the first value to the
%      second one, in step with the chamber pressure.
%   3. Torque without friction = measured torque - friction.
% This is done separately for the up switch and for the down switch.
%
% POWER AND ENERGY (positive = from the oil to the shaft):
%   Power  = torque x speed (rad/s).
%   Energy = power added up over time. It is counted only during each switch, from its SSV-on
%   command to 100 ms after its SSV-off command (the gray areas). Between the switches the line
%   stays flat, because the shaft only turns against friction there. The energy of the down switch
%   is added to that of the up switch, so the last value is the total of the pair.
%
% DATA FILES for the default case (mode 2, 600 rpm), in FINAL_DATA_AND_FIGURES/MODE_2/data:
%   20261231_024120_speedsweep_parameters.txt                            torque reading at rest
%   20261231_024142_cycle_a_6_auto_A494_B1508psi_-565rpm_data.csv        chamber pressure, speed, torque
%   20261231_024142_cycle_a_6_auto_A494_B1508psi_-565rpm_coil_events.csv valve command times
%   20261231_024411_cycle_a_6_rail_A494_B1508psi_-565rpm_data.csv        rail-side pressure
%   20261231_024411_cycle_a_6_rail_A494_B1508psi_-565rpm_coil_events.csv valve command times
% The files of every other mode and speed are listed in "recordings" at the end of this script.
%
% Put this file in NEW BUILD DATA COLLECTION (or in FINAL_DATA_AND_FIGURES) and press Run.
% It saves fig_sample_case.pdf, .eps and .png next to this file.

%% ------------------------------ Settings ------------------------------
mode         = 2;                   % 1 or 2
speed        = 600;                 % rpm setting: 600 to 1400 in mode 1, 600 to 1500 in mode 2
pair         = 2;                   % which of the three up-and-down pairs (1 is the first after starting)
showFriction = false;               % true: also draw the friction that is subtracted

tShow     = [-50 1300];             % ms, time shown. 0 = SSV-on command of the up switch
pLim      = [];                     % MPa, for example [0 16].      [] = chosen to fit the data
rpmLim    = [];                     % rpm, for example [0 1000].    [] = chosen to fit the data
tqLim     = [];                     % N m, for example [-1 1.5].    [] = chosen to fit the data
powLim    = [];                     % W,   for example [-60 60].    [] = chosen to fit the data
enLim     = [];                     % J,   for example [-4 6].      [] = chosen to fit the data
tCount    = 0.100;                  % s after the SSV-off command still counted in the energy
smoothP   = 5;                      % ms, moving mean on pressure (drawing only)
smoothW   = 10;                     % ms, moving mean on speed, torque and power (drawing only)

figSize   = [3.5 6.2];              % in, width and height (3.5 = one IEEE column)
fontName  = 'Helvetica';
fontSize  = 8;                      % pt
lineWidth = 1.0;                    % pt
cRail     = [235 104 52]/255;       % orange
cBlue     = [42 120 214]/255;       % chamber pressure, friction removed
cGray     = [0.55 0.55 0.55];       % as measured
cShade    = [0.93 0.93 0.93];       % the time counted in the energy
cInk      = [0.15 0.15 0.15];

%% ------------------------------ Import the data ------------------------------
here = fileparts(mfilename('fullpath'));
root = fullfile(here, 'FINAL_DATA_AND_FIGURES');
if ~exist(root, 'dir'), root = here; end                            % also works inside that folder
[folder, info, runs] = recordings(root, mode);                      % folder and file names
i = find([runs{:,1}] == speed);
if isempty(i), error('Mode %d has no run at %d rpm.', mode, speed); end
rest = read_value(fullfile(folder, info), 'torque at rest');        % N m, sensor reading at standstill
ch   = read_switches(fullfile(folder, runs{i,2}), pair, rest);      % chamber run:   ch(1) = up, ch(2) = down
ra   = read_switches(fullfile(folder, runs{i,3}), pair, rest);      % rail-side run: ra(1) = up, ra(2) = down

%% ------------------------------ Remove the friction ------------------------------
f0 = zeros(1, 2);  f1 = f0;  E = zeros(2, 2);
for c = 1:2                                                         % 1 = up, 2 = down
    s = ch(c);
    before = s.t >= -0.090 & s.t < 0;                               % steady, on the old rail
    after  = s.t >= s.tOff + 0.200 & s.t <= s.tOff + 0.450;         % steady, on the new rail
    f0(c) = mean(s.tq(before));                                     % N m, negative: it brakes the shaft
    f1(c) = mean(s.tq(after));
    p = movmean(s.p, 5);
    x = (p - mean(s.p(before)))/(mean(s.p(after)) - mean(s.p(before)));     % 0 = old rail, 1 = new rail
    friction{c} = f0(c) + (f1(c) - f0(c))*min(max(x, 0), 1);        %#ok<AGROW>
    noFric{c}   = s.tq - friction{c};                               %#ok<AGROW> % torque without friction

    w        = s.rpm*2*pi/60;                                       % rad/s
    power{c} = [s.tq.*w, noFric{c}.*w];                             %#ok<AGROW> % W: as measured, friction removed
    counted  = s.t >= 0 & s.t <= s.tOff + tCount;                   % the energy is counted here only
    run = zeros(numel(s.t), 2);                                     % J, running energy of this switch
    run(counted,:) = cumtrapz(s.t(counted), power{c}(counted,:));
    last = find(counted, 1, 'last');
    E(c,:) = run(last,:);                                           % J: as measured, friction removed
    run(last+1:end,1) = E(c,1);  run(last+1:end,2) = E(c,2);        % flat after the switch
    energy{c} = run;                                                %#ok<AGROW>
end

%% ------------------------------ Put both switches on one time axis ------------------------------
% The down switch is placed where it happened in the chamber run. The rail-side run used the same
% valve commands, so its two switches are lined up on the same two SSV-on commands.
wait = ch(2).t0 - ch(1).t0;                                         % s, from SSV on (up) to SSV on (down)
t    = [ch(1).t; ch(2).t + wait];     tRail = [ra(1).t; ra(2).t + wait];
pCh  = [ch(1).p; ch(2).p];            pRail = [ra(1).p; ra(2).p];
rpm  = [ch(1).rpm; ch(2).rpm];        tq    = [ch(1).tq; ch(2).tq];
friction = [friction{1}; friction{2}];  noFric = [noFric{1}; noFric{2}];
power  = [power{1}; power{2}];
energy = [energy{1}; energy{2} + repmat(E(1,:), numel(ch(2).t), 1)];        % the down switch is added to the up switch
area   = [0, ch(1).tOff + tCount; wait, wait + ch(2).tOff + tCount]*1000;   % ms, the counted times

%% ------------------------------ Draw ------------------------------
f = figure('Color', 'w', 'WindowStyle', 'normal', 'Units', 'inches', 'Position', [1 1 figSize], ...
    'PaperUnits', 'inches', 'PaperSize', figSize, 'PaperPosition', [0 0 figSize]);
if exist('theme') > 0, try, theme(f, 'light'); catch, end, end      %#ok<EXIST> % ignore dark mode
font = {'FontName', fontName, 'FontSize', fontSize};
left = 0.54;  bottom = 0.38;  top = 0.24;  gap = 0.13;  w = figSize(1) - left - 0.12;
h    = (figSize(2) - bottom - top - 4*gap)/5;
MPa  = 0.00689476;                                                  % recordings are in psi
in   = t >= tShow(1)/1000 & t <= tShow(2)/1000;                     % the part that is shown
if isempty(pLim),   pLim   = [0, 4*ceil(max([pRail; pCh])*MPa/4) + 4]; end     % room for the legend
if isempty(rpmLim), rpmLim = [0, 200*ceil(max(rpm(in))/200)]; end
if isempty(tqLim),  tqLim  = [floor(min(tq(in))*2)/2, ceil(max(noFric(in))*2)/2 + 0.5]; end     % room for the legend
if isempty(powLim), v = movmean(power(in,:), smoothW);  powLim = [20*floor(min(v(:))/20), 20*ceil(max(v(:))/20)]; end
if isempty(enLim),  enLim = [2*floor(min(energy(:))/2), 2*ceil(max(energy(:))/2)]; end
yLims = {pLim, rpmLim, tqLim, powLim, enLim};
yNames = {'Pressure (MPa)', 'Speed (rpm)', 'Torque (N m)', 'Power (W)', 'Energy (J)'};
for r = 1:5
    ax = axes('Parent', f, 'Units', 'inches', 'Position', [left, bottom + (5-r)*(h+gap), w, h]);
    hold(ax, 'on');
    if r >= 4                                                       % gray: the time counted in the energy
        for c = 1:2
            patch(area(c,[1 2 2 1]), yLims{r}([1 1 2 2]), cShade, 'Parent', ax, 'EdgeColor', 'none');
        end
    end
    for x = [0 wait*1000], plot(ax, [x x], yLims{r}, ':', 'Color', [0.5 0.5 0.5], 'LineWidth', 0.5); end    % SSV on
    line = @(x, y, n, colour) plot(ax, x*1000, movmean(y, n), 'Color', colour, 'LineWidth', lineWidth);
    if r == 1
        H = [line(tRail, pRail*MPa, smoothP, cRail), line(t, pCh*MPa, smoothP, cBlue)];
        names = {'Rail side', 'Chamber'};
    elseif r == 2
        H = line(t, rpm, smoothW, cInk);  names = {};
    elseif r == 3
        plot(ax, tShow, [0 0], '-', 'Color', [0.6 0.6 0.6], 'LineWidth', 0.5);
        H = [line(t, tq, smoothW, cGray), line(t, noFric, smoothW, cBlue)];
        names = {'Measured', 'Friction removed'};
        if showFriction
            H(3) = plot(ax, t*1000, friction, '--', 'Color', cRail, 'LineWidth', lineWidth);  names{3} = 'Friction';
        end
    else
        plot(ax, tShow, [0 0], '-', 'Color', [0.6 0.6 0.6], 'LineWidth', 0.5);
        Y = movmean(power, smoothW);  if r == 5, Y = energy; end        % column 1: as measured, 2: friction removed
        plot(ax, t*1000, Y(:,1), 'Color', cGray, 'LineWidth', lineWidth);
        plot(ax, t*1000, Y(:,2), 'Color', cBlue, 'LineWidth', lineWidth);  names = {};
    end
    set(ax, font{:}, 'Box', 'off', 'TickDir', 'out', 'LineWidth', 0.5, 'TickLength', [0.01 0.01], ...
        'XColor', cInk, 'YColor', cInk, 'YGrid', 'on', 'GridColor', [0.8 0.8 0.8], 'GridAlpha', 0.6, ...
        'XLim', tShow, 'YLim', yLims{r}, 'XTick', 0:200:tShow(2));
    if r == 1
        heads = {'Up: rail A to B', 'Down: rail B to A'};
        for c = 1:2
            text((c-1)*wait*1000, yLims{1}(2)*1.04, heads{c}, 'Parent', ax, font{:}, 'Color', cInk, 'VerticalAlignment', 'bottom');
        end
    end
    ylabel(ax, yNames{r}, font{:}, 'Units', 'inches', 'Position', [-0.38 h/2 0]);
    if r < 5, set(ax, 'XTickLabel', []); else, xlabel(ax, 'Time after the first SSV command (ms)', font{:}); end
    if ~isempty(names)
        legend(ax, H, names, 'Location', 'northeast', 'Orientation', 'horizontal', 'Box', 'off', font{:});
    end
end

%% ------------------------------ Save ------------------------------
out = fullfile(here, 'fig_sample_case');
vec = {'-vector'};  if exist('OCTAVE_VERSION', 'builtin'), vec = {}; end   % needs R2021b or newer
print(f, [out '.pdf'], '-dpdf', vec{:});
print(f, [out '.eps'], '-depsc', '-loose', vec{:});
print(f, [out '.png'], '-dpng', '-r300');

%% ------------------------------ Numbers for the text ------------------------------
fprintf('\nMode %d, %d rpm setting, pair %d, %.0f ms between the two SSV-on commands\n', mode, speed, pair, wait*1000);
way = {'up', 'down'};
for c = 1:2
    fprintf('%-5s friction torque %.3f N m before, %.3f N m after.  Oil to shaft: %.2f J as measured, %.2f J with friction removed\n', ...
        way{c}, -f0(c), -f1(c), E(c,:));
end
fprintf('both  oil to shaft: %.2f J as measured, %.2f J with friction removed\n', sum(E, 1));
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

function sw = read_switches(file, pairs, rest)
% Cut one recording into switches, each with t = 0 at its SSV-on command.
% rest = torque reading at rest (N m); NaN: use the reading just before each switch (motor off).
% sw(pair, 1) = up, sw(pair, 2) = down, with .t (s), .p (psi), .rpm, .tq (N m), .tOff, .t0 (s).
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
        s.t0   = t0;                                                % time of the SSV-on command in the recording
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
