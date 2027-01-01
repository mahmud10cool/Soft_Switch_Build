function fig_friction
%FIG_FRICTION  Friction torque of the shaft against speed, at the two rail pressures.
%
% It shows the friction that the energy correction uses: the steady torque before and after
% each switch of the mode 2 speed sweep, when the SSV is centered and there is no pressure
% difference across the pump/motor.
%
% Stand-alone: this file needs no other file except the recordings.
% Put it in NEW BUILD DATA COLLECTION (or in FINAL_DATA_AND_FIGURES) and press Run.
% It saves fig_friction.pdf, .eps and .png next to this file.

%% ------------------------------ Settings ------------------------------
pairs     = [2 3];                  % up-and-down pairs used (pair 1 is left out)
before    = [-0.090 0];             % s from the SSV-on command:  steady torque before the switch
after     = [0.200 0.450];          % s from the SSV-off command: steady torque after the switch

units     = 'MPa';                  % 'MPa' or 'psi', for the two labels
rpmLim    = [400 1600];             % speed axis
tqLim     = [0 0.5];                % torque axis, N m

figSize   = [3.5 2.0];              % in, width and height (3.5 = one IEEE column)
fontName  = 'Helvetica';
fontSize  = 8;                      % pt
lineWidth = 1.0;                    % pt
cRail     = [42 120 214; 235 104 52]/255;       % low rail, high rail
cInk      = [0.15 0.15 0.15];

%% ------------------------------ Read the data ------------------------------
here    = fileparts(mfilename('fullpath'));
dataDir = fullfile(here, 'FINAL_DATA_AND_FIGURES', 'MODE_2', 'data');
if ~exist(dataDir, 'dir'), dataDir = fullfile(here, 'MODE_2', 'data'); end
if ~exist(dataDir, 'dir'), error('Put this file in NEW BUILD DATA COLLECTION or in FINAL_DATA_AND_FIGURES.'); end
d = dir(fullfile(dataDir, '*_parameters.txt'));                     % lists the files of each speed
if isempty(d), error('No *_parameters.txt in %s', dataDir); end
n    = sort({d.name});
txt  = fileread(fullfile(dataDir, n{end}));
val  = @(name) str2double(regexp(txt, [name '\s+([-\d.]+)'], 'tokens', 'once'));
rest = val('torque at rest');                                       % N m, removed below
psi  = [val('rail A') val('rail B')];
runs = regexp(txt, '(\d+) rpm  chamber: (\S+)\.mat\s+rail:\s+(\S+)\.mat', 'tokens');
if isempty(runs), error('No runs listed in %s', n{end}); end

%% ------------------------------ Friction at every speed ------------------------------
% An up switch starts on the low rail and ends on the high rail; a down switch the other way.
N = numel(runs);  set0 = zeros(N, 1);  rpm = zeros(N, 2);  tq = rpm;  lo = rpm;  hi = rpm;
for i = 1:N
    set0(i) = str2double(runs{i}{1});
    W = cell(1, 2);  T = W;                                         % {low rail, high rail}
    for file = runs{i}(2:3)                                         % chamber run and rail run
        sw = read_switches(fullfile(dataDir, file{1}), pairs, rest);
        for q = 1:numel(pairs)
            for c = 1:2                                             % 1 = up, 2 = down
                s  = sw(q,c);
                k0 = s.t >= before(1) & s.t < before(2);
                k1 = s.t >= s.tOff + after(1) & s.t <= s.tOff + after(2);
                W{c}(end+1)   = mean(s.rpm(k0));  T{c}(end+1)   = -mean(s.tq(k0));
                W{3-c}(end+1) = mean(s.rpm(k1));  T{3-c}(end+1) = -mean(s.tq(k1));
            end
        end
    end
    for p = 1:2
        rpm(i,p) = mean(W{p});  tq(i,p) = mean(T{p});  lo(i,p) = min(T{p});  hi(i,p) = max(T{p});
    end
end

%% ------------------------------ Draw ------------------------------
if strcmp(units, 'MPa'), lab = arrayfun(@(x) sprintf('%.1f MPa', x*0.00689476), psi, 'UniformOutput', false);
else, lab = arrayfun(@(x) sprintf('%.0f psi', x), psi, 'UniformOutput', false); end

f = figure('Color', 'w', 'WindowStyle', 'normal', 'Units', 'inches', 'Position', [1 1 figSize], ...
    'PaperUnits', 'inches', 'PaperSize', figSize, 'PaperPosition', [0 0 figSize]);
if exist('theme') > 0, try, theme(f, 'light'); catch, end, end      %#ok<EXIST> % ignore dark mode
font = {'FontName', fontName, 'FontSize', fontSize};
ax = axes('Parent', f, 'Units', 'inches', 'Position', [0.48 0.40 figSize(1)-0.62 figSize(2)-0.50]);
hold(ax, 'on');
mark = 'os';
for p = 1:2
    for i = 1:N                                                     % bar = lowest to highest
        plot(ax, rpm(i,p)*[1 1], [lo(i,p) hi(i,p)], '-', 'Color', cRail(p,:), 'LineWidth', 0.5);
    end
    plot(ax, rpm(:,p), tq(:,p), ['-' mark(p)], 'Color', cRail(p,:), 'MarkerFaceColor', cRail(p,:), ...
        'MarkerSize', 3.5, 'LineWidth', lineWidth);
    text(rpm(N,p), hi(N,p) + 0.025, lab{p}, 'Parent', ax, font{:}, 'Color', cInk, 'HorizontalAlignment', 'center');
end
set(ax, font{:}, 'Box', 'off', 'TickDir', 'out', 'LineWidth', 0.5, 'TickLength', [0.01 0.01], ...
    'XColor', cInk, 'YColor', cInk, 'YGrid', 'on', 'GridColor', [0.8 0.8 0.8], 'GridAlpha', 0.6, ...
    'XLim', rpmLim, 'YLim', tqLim, 'XTick', rpmLim(1):200:rpmLim(2), 'YTick', tqLim(1):0.1:tqLim(2));
xlabel(ax, 'Shaft speed (rpm)', font{:});
ylabel(ax, 'Friction torque (N m)', font{:});

%% ------------------------------ Save ------------------------------
out = fullfile(here, 'fig_friction');
vec = {'-vector'};  if exist('OCTAVE_VERSION', 'builtin'), vec = {}; end   % needs R2021b or newer
print(f, [out '.pdf'], '-dpdf', vec{:});
print(f, [out '.eps'], '-depsc', '-loose', vec{:});
print(f, [out '.png'], '-dpng', '-r300');

%% ------------------------------ Numbers for the text ------------------------------
fprintf('%8s   %26s   %26s\n', 'setting', lab{:});
for i = 1:N
    fprintf('%8d   %5.0f rpm %.3f (%.3f-%.3f)   %5.0f rpm %.3f (%.3f-%.3f) N m\n', set0(i), ...
        rpm(i,1), tq(i,1), lo(i,1), hi(i,1), rpm(i,2), tq(i,2), lo(i,2), hi(i,2));
end
end

% ==========================================================================
function sw = read_switches(file, pairs, rest)
% Cut one recording into switches, each with t = 0 at its SSV-on command.
% sw(pair, 1) = up, sw(pair, 2) = down, with .t (s), .p (psi), .rpm, .tq (N m), .tOff (s).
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
        s.tq   = M(k,4) - rest;                                     % > 0: the oil drives the shaft
        s.tOff = tE(find(nr == n & ssv & ~on & tE > t0, 1)) - t0;
        sw(i,c) = s;                                                %#ok<AGROW>
    end
end
end
