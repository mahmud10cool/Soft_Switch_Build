function fig1_mode2_motor_off
%FIG1_MODE2_MOTOR_OFF  Mode 2 with the electric motor off: the oil alone turns the shaft.
%
% Stand-alone: this file needs no other file except the recordings.
% Put it in FINAL_DATA_AND_FIGURES (next to MODE_2) and press Run.
% It saves fig1_mode2_motor_off.pdf, .eps and .png next to this file.

%% ------------------------------ Settings ------------------------------
chamberRun = '20261231_024752';     % recording with the sensor on the chamber
railRun    = '20261231_024824';     % recording with the sensor on the rail side
pairs      = [2 3];                 % up-and-down pairs averaged (pair 1 is left out)

units      = 'MPa';                 % 'MPa' or 'psi'
tShow      = [-50 400];             % ms, time shown around the SSV-on command
pLim       = [2 12];                % pressure axis, in MPa (converted if units = 'psi')
rpmLim     = [-50 1000];             % speed axis
tqLim      = [-0.4 0.8];            % torque axis, N m
smoothP    = 5;                     % ms, moving mean on pressure (drawing only)
smoothW    = 10;                    % ms, moving mean on speed and torque (drawing only)

figSize    = [3.5 3.3];             % in, width and height (3.5 = one IEEE column)
fontName   = 'Helvetica';
fontSize   = 8;                     % pt
lineWidth  = 1.0;                   % pt
cRail      = [235 104  52]/255;     % orange
cChamber   = [ 42 120 214]/255;     % blue
cInk       = [0.15 0.15 0.15];      % speed, torque, axes

%% ------------------------------ Read the data ------------------------------
here = fileparts(mfilename('fullpath'));
dataDir = fullfile(here, 'MODE_2', 'data');
if ~exist(dataDir, 'dir'), dataDir = fullfile(here, 'data'); end    % also works inside MODE_2
if ~exist(dataDir, 'dir'), error('Put this file in FINAL_DATA_AND_FIGURES, next to MODE_2.'); end
ch = read_switches(dataDir, chamberRun, pairs);
ra = read_switches(dataDir, railRun,    pairs);

%% ------------------------------ Draw ------------------------------
toUnit = 1;  pName = 'Pressure (psi)';                              % recordings are in psi
if strcmp(units, 'MPa'), toUnit = 0.00689476;  pName = 'Pressure (MPa)';
else, pLim = round(pLim/0.00689476/100)*100; end

f = figure('Color', 'w', 'WindowStyle', 'normal', 'Units', 'inches', 'Position', [1 1 figSize], ...
    'PaperUnits', 'inches', 'PaperSize', figSize, 'PaperPosition', [0 0 figSize]);
if exist('theme') > 0, try, theme(f, 'light'); catch, end, end      %#ok<EXIST> % ignore dark mode

left = 0.54;  right = 0.14;  bottom = 0.38;  top = 0.42;  gapX = 0.14;  gapY = 0.12;   % in
w = (figSize(1) - left - right - gapX)/2;  h = (figSize(2) - bottom - top - 2*gapY)/3;
yNames = {pName, 'Speed (rpm)', 'Torque (N m)'};  yLims = {pLim, rpmLim, tqLim};
heads  = {'Up: rail A to B', 'Down: rail B to A'};
font   = {'FontName', fontName, 'FontSize', fontSize};
tms    = (tShow(1):tShow(2))';                                      % 1 ms grid

for c = 1:2                                                         % 1 = up, 2 = down
    for r = 1:3                                                     % pressure, speed, torque
        ax = axes('Parent', f, 'Units', 'inches', ...
            'Position', [left + (c-1)*(w+gapX), bottom + (3-r)*(h+gapY), w, h]);
        hold(ax, 'on');
        plot(ax, [0 0], yLims{r}, ':', 'Color', [0.5 0.5 0.5], 'LineWidth', 0.5);   % SSV on
        if r == 1
            plot(ax, tms, toUnit*mean_curve(ra(:,c), 'p', tms, smoothP), 'Color', cRail,    'LineWidth', lineWidth);
            plot(ax, tms, toUnit*mean_curve(ch(:,c), 'p', tms, smoothP), 'Color', cChamber, 'LineWidth', lineWidth);
            text(w/2, h + 0.05, heads{c}, 'Parent', ax, 'Units', 'inches', font{:}, ...
                'Color', cInk, 'HorizontalAlignment', 'center', 'VerticalAlignment', 'baseline');
        elseif r == 2
            plot(ax, tms, mean_curve(ch(:,c), 'rpm', tms, smoothW), 'Color', cInk, 'LineWidth', lineWidth);
        else
            plot(ax, tms, mean_curve(ch(:,c), 'tq', tms, smoothW), 'Color', cInk, 'LineWidth', lineWidth);
        end
        set(ax, font{:}, 'Box', 'off', 'TickDir', 'out', 'LineWidth', 0.5, 'TickLength', [0.015 0.015], ...
            'XColor', cInk, 'YColor', cInk, 'YGrid', 'on', 'GridColor', [0.8 0.8 0.8], 'GridAlpha', 0.6, ...
            'XLim', tShow, 'YLim', yLims{r});
        if r == 2, set(ax, 'YTick', 0:500:rpmLim(2)); end
        if r < 3, set(ax, 'XTickLabel', []); else, xlabel(ax, 'Time after SSV on (ms)', font{:}); end
        if c == 1, ylabel(ax, yNames{r}, font{:}, 'Units', 'inches', 'Position', [-0.38 h/2 0]);
        else, set(ax, 'YTickLabel', []); end
    end
end

% Legend, centred on top
a = axes('Parent', f, 'Units', 'inches', 'Position', [0 figSize(2)-0.18 figSize(1) 0.16]);
hold(a, 'on');  x = figSize(1)/2;
plot(a, x - 0.85 + [0 0.18], [0 0], 'Color', cRail,    'LineWidth', 1.5);
plot(a, x + 0.15 + [0 0.18], [0 0], 'Color', cChamber, 'LineWidth', 1.5);
text(x - 0.62, 0, 'Rail side', 'Parent', a, font{:}, 'Color', cInk);
text(x + 0.38, 0, 'Chamber',   'Parent', a, font{:}, 'Color', cInk);
set(a, 'XLim', [0 figSize(1)], 'YLim', [-1 1], 'Visible', 'off');

%% ------------------------------ Save ------------------------------
out = fullfile(here, 'fig1_mode2_motor_off');
vec = {'-vector'};  if exist('OCTAVE_VERSION', 'builtin'), vec = {}; end   % needs R2021b or newer
print(f, [out '.pdf'], '-dpdf', vec{:});
print(f, [out '.eps'], '-depsc', '-loose', vec{:});
print(f, [out '.png'], '-dpng', '-r300');

%% ------------------------------ Numbers for the text ------------------------------
% Work the oil does on the shaft while it drives it (torque > 0). Only the torque reading at
% rest is removed; there is no friction correction.
names = {'Up', 'Down'};
for c = 1:2
    E = zeros(1, numel(pairs));  top = E;
    for i = 1:numel(pairs)
        s = ch(i,c);  k = s.t >= 0;
        P = s.tq.*s.rpm*2*pi/60;                                    % W
        E(i) = trapz(s.t(k), max(movmean(P(k), 5), 0));             % J
        top(i) = max(movmean(s.rpm, 10));
    end
    fprintf('%-4s: %.2f J to the shaft, top speed %.0f rpm (mean of %d switches)\n', ...
        names{c}, mean(E), mean(top), numel(pairs));
end
end

% ==========================================================================
function sw = read_switches(dataDir, stamp, pairs)
% Cut one recording into switches, each with t = 0 at its SSV-on command.
% sw(pair, 1) = up, sw(pair, 2) = down, with .t (s), .p (psi), .rpm and .tq (N m).
d = dir(fullfile(dataDir, [stamp '*_data.csv']));
if numel(d) ~= 1, error('Expected one file %s*_data.csv in %s, found %d.', stamp, dataDir, numel(d)); end
file = fullfile(dataDir, d.name(1:end-9));                          % without _data.csv
M = dlmread([file '_data.csv'], ',', 1, 0);                         %#ok<DLMRD> % t, pressure, speed, torque
fid = fopen([file '_coil_events.csv']);                             % t, switch number, coil, on/off
if fid < 0, error('Cannot open %s_coil_events.csv', file); end
C = textscan(fid, '%f %f %s %f', 'Delimiter', ',', 'HeaderLines', 1);
fclose(fid);
tE = C{1};  nr = C{2};  ssvOn = strncmp(C{3}, 'SSV', 3) & C{4} == 1;

for i = 1:numel(pairs)
    for c = 1:2
        n  = 2*pairs(i) - 2 + c;                                    % pair n = switches 2n-1 and 2n
        t0 = tE(find(nr == n & ssvOn, 1));
        if isempty(t0), error('Switch %d is not in %s', n, file); end
        tEnd = tE(find(nr == n + 1, 1));                            % stop before the next switch
        if isempty(tEnd), tEnd = inf; end
        k = M(:,1) >= t0 - 0.095 & M(:,1) < tEnd;
        rest  = mean(M(k & M(:,1) < t0, 4));                        % torque reading with the shaft at rest
        s.t   = M(k,1) - t0;
        s.p   = M(k,2);
        s.rpm = -M(k,3);                                            % sensor reads this direction as negative
        s.tq  = M(k,4) - rest;                                      % > 0: the oil drives the shaft
        sw(i,c) = s;                                                %#ok<AGROW>
    end
end
end

function y = mean_curve(sw, field, tms, smooth)
% Smooth each repeated switch, then average them on the common time grid (1 kHz data)
Y = zeros(numel(tms), numel(sw));
for i = 1:numel(sw)
    Y(:,i) = interp1(sw(i).t, movmean(sw(i).(field), smooth), tms/1000);
end
y = mean(Y, 2);
end
