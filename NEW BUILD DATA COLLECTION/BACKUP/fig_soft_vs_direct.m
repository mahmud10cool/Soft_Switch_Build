function fig_soft_vs_direct
%FIG_SOFT_VS_DIRECT  Chamber pressure with the soft switch and with direct switching.
%
% Stand-alone: this file needs no other file except the recordings.
% Put it in NEW BUILD DATA COLLECTION (next to 12_15_2026 and FINAL_DATA_AND_FIGURES)
% and press Run. It saves fig_soft_vs_direct.pdf, .eps and .png next to this file.

%% ------------------------------ Settings ------------------------------
% Soft-switch runs to draw: one row per curve, [mode, rpm setting], at most 3 rows.
%   mode 1: 600 to 1400 rpm     mode 2: 600 to 1500 rpm     [2 0] = mode 2 with the motor off
softRuns    = [2 0];                % for example [2 0; 2 600; 1 600]
softPairs   = [2 3];                % up-and-down pairs averaged (pair 1 is left out)

directRuns  = {'20261223_175904', '20261223_180122'};
directPairs = [2 3 4 5];            % pairs averaged from each direct run

% What is t = 0?
%   'start'  the command that starts the switch: SSV on (soft), PRV (direct)
%   'prv'    the PRV command in every curve
alignTo     = 'start';

units       = 'MPa';                % 'MPa' or 'psi'
tShow       = [0 350];               % ms. The direct recordings have no data before t = 0
pLim        = [2 12];               % pressure axis, in MPa (converted if units = 'psi')
smoothP     = 3;                    % ms, moving mean on pressure (drawing only)

figSize     = [3.5 2.0];            % in, width and height (3.5 = one IEEE column)
fontName    = 'Helvetica';
fontSize    = 8;                    % pt
lineWidth   = 1.0;                  % pt
cDirect     = [0.40 0.40 0.40];     % gray
cSoft       = [42 120 214; 235 104 52; 27 175 122]/255;    % blue, orange, green
cInk        = [0.15 0.15 0.15];

%% ------------------------------ Read the data ------------------------------
here      = fileparts(mfilename('fullpath'));
directDir = fullfile(here, '12_15_2026', 'data');
softRoot  = fullfile(here, 'FINAL_DATA_AND_FIGURES');
if ~exist(directDir, 'dir') || ~exist(softRoot, 'dir')
    error('Put this file in the folder that holds 12_15_2026 and FINAL_DATA_AND_FIGURES.');
end
if size(softRuns, 1) > size(cSoft, 1), error('At most %d soft-switch runs.', size(cSoft, 1)); end

direct = [];
for i = 1:numel(directRuns)
    direct = [direct; read_switches(one_file(directDir, [directRuns{i} '_directs_*_data.csv']), directPairs, alignTo)]; %#ok<AGROW>
end
curves = {direct};  names = {'Direct'};  colours = cDirect;
for i = 1:size(softRuns, 1)
    curves{end+1} = read_switches(soft_file(softRoot, softRuns(i,1), softRuns(i,2)), softPairs, alignTo); %#ok<AGROW>
    if softRuns(i,2) == 0, names{end+1} = sprintf('Mode %d, motor off', softRuns(i,1)); %#ok<AGROW>
    else, names{end+1} = sprintf('Mode %d, %d rpm', softRuns(i,:)); end                 %#ok<AGROW>
    colours(end+1,:) = cSoft(i,:);                                                      %#ok<AGROW>
end
if size(softRuns, 1) == 1, names{2} = ['Soft switch (' lower(names{2}(1)) names{2}(2:end) ')']; end

%% ------------------------------ Draw ------------------------------
toUnit = 1;  pName = 'Chamber pressure (psi)';                      % recordings are in psi
if strcmp(units, 'MPa'), toUnit = 0.00689476;  pName = 'Chamber pressure (MPa)';
else, pLim = round(pLim/0.00689476/100)*100; end

f = figure('Color', 'w', 'WindowStyle', 'normal', 'Units', 'inches', 'Position', [1 1 figSize], ...
    'PaperUnits', 'inches', 'PaperSize', figSize, 'PaperPosition', [0 0 figSize]);
if exist('theme') > 0, try, theme(f, 'light'); catch, end, end      %#ok<EXIST> % ignore dark mode

font  = {'FontName', fontName, 'FontSize', fontSize};
twoRows = numel(names) > 3;                                         % legend needs a second row
left  = 0.52;  right = 0.14;  bottom = 0.38;  top = 0.42 + 0.15*twoRows;  gapX = 0.14;     % in
w     = (figSize(1) - left - right - gapX)/2;  h = figSize(2) - bottom - top;
heads = {'Up: rail A to B', 'Down: rail B to A'};
tms   = (tShow(1):tShow(2))';                                       % 1 ms grid
if strcmp(alignTo, 'prv'), tName = 'Time after PRV on (ms)'; else, tName = 'Time after command (ms)'; end

for c = 1:2                                                         % 1 = up, 2 = down
    ax = axes('Parent', f, 'Units', 'inches', 'Position', [left + (c-1)*(w+gapX), bottom, w, h]);
    hold(ax, 'on');
    for i = 1:numel(curves)
        plot(ax, tms, toUnit*mean_curve(curves{i}(:,c), tms, smoothP), 'Color', colours(i,:), 'LineWidth', lineWidth);
    end
    set(ax, font{:}, 'Box', 'off', 'TickDir', 'out', 'LineWidth', 0.5, 'TickLength', [0.015 0.015], ...
        'XColor', cInk, 'YColor', cInk, 'YGrid', 'on', 'GridColor', [0.8 0.8 0.8], 'GridAlpha', 0.6, ...
        'XLim', tShow, 'YLim', pLim, 'XTick', 100*ceil(tShow(1)/100)+0:100:tShow(2));
    text(w/2, h + 0.05, heads{c}, 'Parent', ax, 'Units', 'inches', font{:}, 'Color', cInk, ...
        'HorizontalAlignment', 'center', 'VerticalAlignment', 'baseline');
    xlabel(ax, tName, font{:});
    if c == 1, ylabel(ax, pName, font{:}, 'Units', 'inches', 'Position', [-0.38 h/2 0]);
    else, set(ax, 'YTickLabel', []); end
end

% Legend, centred on top (two per row when there are four curves)
a = axes('Parent', f, 'Units', 'inches', 'Position', [0 0 figSize]);
hold(a, 'on');
rows = {1:numel(names)};  if twoRows, rows = {1:2, 3:4}; end
for r = 1:numel(rows)
    wide = 0.22 + 0.060*fontSize/8*cellfun(@numel, names(rows{r}));  gap = 0.14;
    x = (figSize(1) - sum(wide) - gap*(numel(wide)-1))/2;  y = figSize(2) - 0.10 - 0.15*(r-1);
    for q = 1:numel(wide)
        i = rows{r}(q);
        plot(a, x + [0 0.16], [y y], 'Color', colours(i,:), 'LineWidth', 1.5);
        text(x + 0.20, y, names{i}, 'Parent', a, font{:}, 'Color', cInk);
        x = x + wide(q) + gap;
    end
end
set(a, 'XLim', [0 figSize(1)], 'YLim', [0 figSize(2)], 'Visible', 'off');

%% ------------------------------ Save ------------------------------
out = fullfile(here, 'fig_soft_vs_direct');
vec = {'-vector'};  if exist('OCTAVE_VERSION', 'builtin'), vec = {}; end   % needs R2021b or newer
print(f, [out '.pdf'], '-dpdf', vec{:});
print(f, [out '.eps'], '-depsc', '-loose', vec{:});
print(f, [out '.png'], '-dpng', '-r300');

%% ------------------------------ Numbers for the text ------------------------------
% 10-90 %   time for the pressure to go from 10 to 90 % of its change
% past      how far the pressure goes past the new rail, in % of the change
% reached   time from t = 0 to 90 % of the change
% loss      CALCULATED, not measured: what direct switching throttles away between the same two
%           pressures, 1/2*dP*dV. dV is the oil the pump moved in that soft switch.
way = {'up', 'down'};
fprintf('%-32s %-5s %10s %10s %8s %12s\n', '', '', '10-90 %', 'reached', 'past', 'loss (calc.)');
for i = 1:numel(curves)
    for c = 1:2
        s = curves{i}(:,c);  R = zeros(numel(s), 4);
        for q = 1:numel(s), R(q,:) = numbers(s(q)); end
        R = mean(R, 1);  txt = '-';  if i > 1, txt = sprintf('%.1f J', R(4)); end
        fprintf('%-32s %-5s %7.0f ms %7.0f ms %6.0f %% %12s\n', names{i}, way{c}, R(1:3), txt);
    end
end
end

% ==========================================================================
function file = one_file(folder, pattern)
d = dir(fullfile(folder, pattern));
if numel(d) ~= 1, error('Expected one file %s in %s, found %d.', pattern, folder, numel(d)); end
file = fullfile(folder, d.name(1:end-9));                           % without _data.csv
end

function file = soft_file(root, mode, rpm)
% Chamber recording of one speed, looked up in the sweep's own *_parameters.txt
folder = fullfile(root, sprintf('MODE_%d', mode), 'data');
if rpm == 0, file = one_file(folder, '*_auto_*_maxonoff_data.csv'); return; end
d = dir(fullfile(folder, '*_parameters.txt'));
if isempty(d), error('No *_parameters.txt in %s', folder); end
n = sort({d.name});
t = regexp(fileread(fullfile(folder, n{end})), sprintf('\\s%d rpm  chamber: (\\S+)\\.mat', rpm), 'tokens', 'once');
if isempty(t), error('Mode %d has no run at %d rpm.', mode, rpm); end
file = fullfile(folder, t{1});
end

function sw = read_switches(file, pairs, alignTo)
% Cut one recording into switches. sw(pair, 1) = up, sw(pair, 2) = down, with
% .t (s, from the chosen command), .p (chamber, psi), .rpm
M = dlmread([file '_data.csv'], ',', 1, 0);                         %#ok<DLMRD> % t, pressure, speed, ...
fid = fopen([file '_coil_events.csv']);                             % t, switch number, coil, on/off
if fid < 0, error('Cannot open %s_coil_events.csv', file); end
C = textscan(fid, '%f %f %s %f', 'Delimiter', ',', 'HeaderLines', 1);
fclose(fid);
tE = C{1};  nr = C{2};  on = C{4} == 1;
prv = strncmp(C{3}, 'PRV', 3) & on;  ssv = strncmp(C{3}, 'SSV', 3) & on;
first = prv;  if any(ssv), first = ssv; end                         % direct runs never use the SSV

for i = 1:numel(pairs)
    for c = 1:2
        n = 2*pairs(i) - 2 + c;                                     % pair n = switches 2n-1 and 2n
        tStart = tE(find(nr == n & first, 1));  tPrv = tE(find(nr == n & prv, 1));
        if isempty(tStart) || isempty(tPrv), error('Switch %d is not in %s', n, file); end
        tEnd = tE(find(nr == n + 1, 1));                            % stop before the next switch
        if isempty(tEnd), tEnd = inf; end
        k = M(:,1) >= tStart - 0.095 & M(:,1) < tEnd;
        if ~any(ssv), k = k & M(:,1) >= tStart - 0.002; end         % direct: logging pauses before it
        t0 = tStart;  if strcmp(alignTo, 'prv'), t0 = tPrv; end
        s.t     = M(k,1) - t0;
        s.p     = M(k,2);
        s.rpm   = -M(k,3);                                          % sensor reads this direction as negative
        s.start = tStart - t0;
        sw(i,c) = s;                                                %#ok<AGROW>
    end
end
end

function y = mean_curve(sw, tms, smooth)
% Smooth each repeated switch, then average them on the common time grid (1 kHz data)
Y = zeros(numel(tms), numel(sw));
for i = 1:numel(sw)
    Y(:,i) = interp1(sw(i).t, movmean(sw(i).p, smooth), tms/1000);
end
y = mean(Y, 2);
end

function R = numbers(s)
t  = s.t - s.start;                                                 % from the start command
p0 = mean(s.p(t < 0.05));                                           % old rail: nothing moves before ~80 ms
p1 = mean(s.p(t > t(end) - 0.2));                                   % new rail: last 200 ms
x  = (movmean(s.p, 5) - p0)/(p1 - p0);
i1 = find(x > 0.1 & t > 0.05, 1);  i9 = find(x > 0.9 & t > 0.05, 1);
k  = t >= t(i1) & t <= t(i9);
dV = 0.8e-6*trapz(t(k), s.rpm(k)/60)/0.8;                           % m^3: 0.8 cc/rev, scaled from 80 to 100 %
R  = [(t(i9) - t(i1))*1000, (s.t(i9))*1000, (max(x) - 1)*100, abs(p1 - p0)*6894.76*dV/2];
end
