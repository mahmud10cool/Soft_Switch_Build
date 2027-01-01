function fig_transition_time
%FIG_TRANSITION_TIME  Transition time against shaft speed, mode 1 and mode 2.
%
% Transition time = time for the chamber pressure to go from 10 to 90 % of its change.
%
% Stand-alone: this file needs no other file except the recordings.
% Put it in NEW BUILD DATA COLLECTION (or in FINAL_DATA_AND_FIGURES) and press Run.
% It saves fig_transition_time.pdf, .eps and .png next to this file.

%% ------------------------------ Settings ------------------------------
pairs      = [2 3];                 % up-and-down pairs used (pair 1 is left out)
showIdeal  = true;                  % dashed line: the same oil moved at a constant shaft speed
showDirect = true;                  % gray lines: direct switching
directMs   = [14 23];               % ms, up and down, from the December 23 direct runs
                                    % (printed by fig_soft_vs_direct.m)
rpmLim     = [400 1500];            % speed axis
timeLim    = [0 175];               % ms

figSize    = [3.5 2.3];             % in, width and height (3.5 = one IEEE column)
fontName   = 'Helvetica';
fontSize   = 8;                     % pt
lineWidth  = 1.0;                   % pt
cMode      = [42 120 214; 235 104 52]/255;      % mode 1 blue, mode 2 orange
cDirect    = [0.50 0.50 0.50];      % gray
cInk       = [0.15 0.15 0.15];

%% ------------------------------ Read the data ------------------------------
here = fileparts(mfilename('fullpath'));
root = fullfile(here, 'FINAL_DATA_AND_FIGURES');
if ~exist(root, 'dir'), root = here; end
T = [];                                         % one row per switch: mode, up/down, setting, rpm, ms, cm^3
for mode = 1:2
    dataDir = fullfile(root, sprintf('MODE_%d', mode), 'data');
    if ~exist(dataDir, 'dir'), error('Put this file in NEW BUILD DATA COLLECTION or in FINAL_DATA_AND_FIGURES.'); end
    d = dir(fullfile(dataDir, '*_parameters.txt'));                 % lists the files of each speed
    if isempty(d), error('No *_parameters.txt in %s', dataDir); end
    n    = sort({d.name});
    txt  = fileread(fullfile(dataDir, n{end}));
    runs = regexp(txt, '(\d+) rpm  chamber: (\S+)\.mat', 'tokens');
    for i = 1:numel(runs)
        if ~exist(fullfile(dataDir, [runs{i}{2} '_data.csv']), 'file'), continue; end
        sw = read_switches(fullfile(dataDir, runs{i}{2}), pairs);
        for q = 1:numel(pairs)
            for c = 1:2, T = [T; mode c str2double(runs{i}{1}) numbers(sw(q,c))]; end   %#ok<AGROW>
        end
    end
end

% Mean, lowest and highest of the repeats
G = unique(T(:,1:3), 'rows');  N = size(G, 1);  m = zeros(N, 3);  lo = m;  hi = m;
for g = 1:N
    X = T(all(T(:,1:3) == repmat(G(g,:), size(T,1), 1), 2), 4:6);
    m(g,:) = mean(X, 1);  lo(g,:) = min(X, [], 1);  hi(g,:) = max(X, [], 1);
end
volume = mean(m(:,3));                                              % cm^3, average of all switches

%% ------------------------------ Draw ------------------------------
f = figure('Color', 'w', 'WindowStyle', 'normal', 'Units', 'inches', 'Position', [1 1 figSize], ...
    'PaperUnits', 'inches', 'PaperSize', figSize, 'PaperPosition', [0 0 figSize]);
if exist('theme') > 0, try, theme(f, 'light'); catch, end, end      %#ok<EXIST> % ignore dark mode
font = {'FontName', fontName, 'FontSize', fontSize};
dash = {'--', 'Color', cInk, 'LineWidth', 0.6};
h  = figSize(2) - 0.66;
ax = axes('Parent', f, 'Units', 'inches', 'Position', [0.50 0.40 figSize(1)-0.64 h]);
hold(ax, 'on');
if showDirect
    for c = 1:2, plot(ax, rpmLim, directMs(c)*[1 1], '-', 'Color', cDirect, 'LineWidth', 0.8); end
    text(rpmLim(1) + 15, directMs(2) + 7, sprintf('Direct: %.0f ms up, %.0f ms down', directMs), ...
        'Parent', ax, font{:}, 'Color', cInk);
end
if showIdeal                                                        % 80 % of the oil, 0.8 cm^3/rev
    x = linspace(520, rpmLim(2), 100);
    plot(ax, x, 0.8*volume./(0.8*x/60)*1000, dash{:});
end
for mode = 1:2
    for c = 1:2
        k = find(G(:,1) == mode & G(:,2) == c);
        for i = k'                                                  % bar = lowest to highest
            plot(ax, m(i,1)*[1 1], [lo(i,2) hi(i,2)], '-', 'Color', cMode(mode,:), 'LineWidth', 0.5);
        end
        face = cMode(mode,:);  if c == 2, face = [1 1 1]; end
        plot(ax, m(k,1), m(k,2), '-o', 'Color', cMode(mode,:), 'MarkerFaceColor', face, ...
            'MarkerSize', 3.5, 'LineWidth', lineWidth);
    end
end
set(ax, font{:}, 'Box', 'off', 'TickDir', 'out', 'LineWidth', 0.5, 'TickLength', [0.01 0.01], ...
    'XColor', cInk, 'YColor', cInk, 'YGrid', 'on', 'GridColor', [0.8 0.8 0.8], 'GridAlpha', 0.6, ...
    'XLim', rpmLim, 'YLim', timeLim, 'XTick', rpmLim(1):200:rpmLim(2), 'YTick', timeLim(1):50:timeLim(2));
xlabel(ax, 'Shaft speed before the switch (rpm)', font{:});
ylabel(ax, '10-90% transition time (ms)', font{:});

% Legend, centred on top
a = axes('Parent', f, 'Units', 'inches', 'Position', [0 figSize(2)-0.18 figSize(1) 0.16]);
hold(a, 'on');
names = {'Mode 1', 'Mode 2', 'Up', 'Down', 'Ideal'};  x = [0.24 0.95 1.66 2.14 2.74];
if ~showIdeal, x = x + 0.30; end
plot(a, x(1) + [0 0.16], [0 0], 'Color', cMode(1,:), 'LineWidth', 1.5);
plot(a, x(2) + [0 0.16], [0 0], 'Color', cMode(2,:), 'LineWidth', 1.5);
plot(a, x(3) + 0.10, 0, 'o', 'Color', cInk, 'MarkerFaceColor', cInk,    'MarkerSize', 3.5);
plot(a, x(4) + 0.10, 0, 'o', 'Color', cInk, 'MarkerFaceColor', [1 1 1], 'MarkerSize', 3.5);
if showIdeal, plot(a, x(5) + [0 0.18], [0 0], dash{:}); end
for i = 1:4 + showIdeal
    text(x(i) + 0.20 + 0.02*(i == 5), 0, names{i}, 'Parent', a, font{:}, 'Color', cInk);
end
set(a, 'XLim', [0 figSize(1)], 'YLim', [-1 1], 'Visible', 'off');

%% ------------------------------ Save ------------------------------
out = fullfile(here, 'fig_transition_time');
vec = {'-vector'};  if exist('OCTAVE_VERSION', 'builtin'), vec = {}; end   % needs R2021b or newer
print(f, [out '.pdf'], '-dpdf', vec{:});
print(f, [out '.eps'], '-depsc', '-loose', vec{:});
print(f, [out '.png'], '-dpng', '-r300');

%% ------------------------------ Numbers for the text ------------------------------
way = {'up', 'down'};
fprintf('Ideal line: %.2f cm^3 of oil moved (from the shaft revolutions, average of all switches)\n', volume);
fprintf('%4s %-5s %8s %9s   %s\n', 'mode', '', 'setting', 'measured', '10-90 % time (lowest-highest)');
for g = 1:N
    fprintf('%4d %-5s %8d %5.0f rpm   %.1f ms (%.0f-%.0f)\n', G(g,1), way{G(g,2)}, G(g,3), m(g,1), m(g,2), lo(g,2), hi(g,2));
end
end

% ==========================================================================
function sw = read_switches(file, pairs)
% Cut one recording into switches, each with t = 0 at its SSV-on command.
% sw(pair, 1) = up, sw(pair, 2) = down, with .t (s), .p (psi), .rpm, .tOff (s).
M = dlmread([file '_data.csv'], ',', 1, 0);                         %#ok<DLMRD> % t, pressure, speed, torque
fid = fopen([file '_coil_events.csv']);                             % t, switch number, coil, on/off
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
            s.tOff = tE(find(nr == n & ssv & ~on & tE > t0, 1)) - t0;
        sw(i,c) = s;                                                %#ok<AGROW>
    end
end
end

function R = numbers(s)
% R = [speed before the switch (rpm), 10-90 % time (ms), oil volume moved (cm^3)]
p  = movmean(s.p, 5);
p0 = mean(s.p(s.t < 0));                                            % old rail
p1 = mean(s.p(s.t >= s.tOff + 0.200 & s.t <= s.tOff + 0.450));      % new rail
x  = (p - p0)/(p1 - p0);
i1 = find(x > 0.1 & s.t > 0, 1);  i9 = find(x > 0.9 & s.t > 0, 1);
k  = s.t >= s.t(i1) & s.t <= s.t(i9);
R  = [mean(s.rpm(s.t >= -0.090 & s.t < 0)), (s.t(i9) - s.t(i1))*1000, ...
      0.8*trapz(s.t(k), s.rpm(k)/60)/0.8];                          % 0.8 cm^3/rev, scaled from 80 to 100 %
end
