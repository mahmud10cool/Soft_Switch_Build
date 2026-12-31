function plot_speed_sweep_overlay_mode1(listFile)
%PLOT_SPEED_SWEEP_OVERLAY_MODE1  Mode 1 (pre/decompression) version of plot_speed_sweep_overlay.m,
% for capture_speed_sweep_mode1.m. All runs on top of each other, one colour per speed:
%   left column = rail runs, right column = chamber runs
%   row 1: pressure, row 2: shaft speed, row 3: shaft torque
%   plot_speed_sweep_overlay_mode1              newest data/*_speedsweep_mode1.mat
%   plot_speed_sweep_overlay_mode1(file)        that list
%
% Shows one up switch and one down switch. In mode 1 the pumping starts when the SSV
% shifts (the PRV only switches after the SSV has centred), so each switch is lined up on
% its own SSV-on command (dotted lines). The down
% switch is placed a fixed time after the up switch, so the dwell before it is cut a
% little shorter at the slower speeds.
% Signals are drawn as the sensors read them: no zero removed, no sign changed.
%
% Saves <list>_overlay.png.

pairs  = 2;           % which up-and-down pair(s) to draw, e.g. 2 or 1:3 (all of them)
preMs  = 150;         % ms shown before the first SSV-on command
postMs = 700;         % ms shown after the second SSV-on command (pumping, PRV, bypass open)
filtMs = 0;           % ms moving mean on speed and torque (0 = raw)

%% Load the list
folder = fileparts(mfilename('fullpath'));
if nargin < 1 || isempty(listFile)
    d = dir(fullfile(folder, 'data', '*_speedsweep_mode1.mat'));
    if isempty(d), error('No *_speedsweep_mode1.mat in %s', fullfile(folder, 'data')); end
    [~, i] = max([d.datenum]);  listFile = fullfile(d(i).folder, d(i).name);
end
listFile = char(listFile);
L = load(listFile);  sw = L.sweep;  info = L.info;
dataDir = fileparts(listFile);
sw = sw(~cellfun(@isempty, {sw.chamber_file}));
if isempty(sw), error('No chamber runs in %s', listFile); end
nS = numel(sw);

%% Read every run and find its SSV-on commands (column 1 = chamber run, 2 = rail run)
R = cell(nS, 2);  gap = inf;
if ~isfield(sw, 'rail_file'), [sw.rail_file] = deal(''); end
for k = 1:nS
    R{k, 1} = readRun(fullfile(dataDir, sw(k).chamber_file), pairs, filtMs);
    if ~isempty(sw(k).rail_file), R{k, 2} = readRun(fullfile(dataDir, sw(k).rail_file), pairs, filtMs); end
    for j = 1:2                                            % shortest up-to-down time (NaN is ignored)
        if ~isempty(R{k, j}), gap = min([gap; R{k, j}.tP(:, 2) - R{k, j}.tP(:, 1)]); end
    end
end
nRail = sum(~cellfun(@isempty, R(:, 2)));
if ~isfinite(gap), error('Pair %s is not in these recordings', mat2str(pairs)); end
pre = preMs/1000;  post = postMs/1000;  cut = gap - min(pre, gap/2);

%% Figure
f = figure('Name', 'Mode 1 speed sweep overlay', 'Color', 'w', 'Position', [80 60 1200 850]);
col = turbo(nS + 2);  col = col(2:end-1, :);               % without the darkest ends
%        run (1 chamber, 2 rail)  signal  label     (3x2, filled row by row)
panel = {2, 1, 'Rail pressure (psi)'; ...
         1, 1, 'Chamber pressure (psi)'; ...
         2, 2, 'Shaft speed (rpm)'; ...
         1, 2, 'Shaft speed (rpm)'; ...
         2, 3, 'Shaft torque (N m)'; ...
         1, 3, 'Shaft torque (N m)'};
ax = cell(1, 6);  h = gobjects(1, nS);
for a = 1:6
    ax{a} = subplot(3, 2, a);  hold on; grid on; box on
    for k = 1:nS
        r = R{k, panel{a, 1}};
        if isempty(r), continue, end
        for p = 1:numel(pairs)
            x = [];  y = [];
            for c = 1:2
                tr = r.t - r.tP(p, c);
                if c == 1, m = tr >= -pre & tr < cut;  x0 = 0;
                else,      m = tr >= cut - gap & tr <= post;  x0 = gap; end
                x = [x; tr(m) + x0; NaN];  y = [y; r.y{panel{a, 2}}(m); NaN]; %#ok<AGROW>
            end
            hl = plot(1000*x, y, 'Color', col(k, :), 'LineWidth', 1.1);
        end
        if a == 6, h(k) = hl; end
    end
    ylabel(panel{a, 3});  xlim(1000*[-pre, gap + post]);
end
% Same scale left and right in every row
for a = [1 3 5]
    y1 = ylim(ax{a});  y2 = ylim(ax{a+1});
    if nRail == 0, y1 = y2; end
    yy = [min(y1(1), y2(1)), max(y1(2), y2(2))];
    ylim(ax{a}, yy);  ylim(ax{a+1}, yy);
end
for a = 1:6
    yy = ylim(ax{a});  ylim(ax{a}, yy);
    for x0 = [0 gap], plot(ax{a}, 1000*[x0 x0], yy, 'k:', 'LineWidth', 1); end
    if a <= 2
        for rail = [info.rail_a_psi info.rail_b_psi]
            plot(ax{a}, 1000*[-pre, gap + post], [rail rail], '--', 'Color', [0.5 0.5 0.5]);
        end
    end
end
title(ax{1}, sprintf('Mode 1 rail runs (%d), pair %s', nRail, mat2str(pairs)));
title(ax{2}, sprintf('Mode 1 chamber runs (%d), pair %s', nS, mat2str(pairs)));
for a = 5:6, xlabel(ax{a}, 'Time after SSV on, switch to rail B (ms). 2nd dotted line: SSV on, switch to rail A'); end
linkaxes([ax{:}], 'x');
names = arrayfun(@(q) sprintf('%d rpm', q.speed_cmd), sw, 'UniformOutput', false);
pos = get(ax{6}, 'Position');
lg = legend(ax{6}, h, names, 'Orientation', 'horizontal');
set(lg, 'Position', [0.13 0.01 0.775 0.03]);               % one row under the figure
set(ax{6}, 'Position', pos);

[~, n] = fileparts(listFile);
out = fullfile(dataDir, [n '_overlay.png']);
exportgraphics(f, out, 'Resolution', 150);
fprintf('%d chamber and %d rail runs drawn. Saved %s\n', nS, nRail, out);
end

% One recording: time, {pressure, speed, torque} and the SSV-on times [to B, to A] per pair.
function r = readRun(file, pairs, filtMs)
S = load(file);
if strcmp(S.info.pressure_sensor, 'rail'), psi = S.P.rail_psi; else, psi = S.P.chamber_psi; end
coil = cellstr(S.E.coil);  on = logical(S.E.on);
r = struct('t', S.P.t_s, 'y', {{psi, S.P.speed_rpm, S.P.torque_nm}}, 'tP', nan(numel(pairs), 2));
for p = 1:numel(pairs)
    for c = 1:2                                            % 1 = to rail B, 2 = to rail A
        i = find(S.E.switch_no == 2*pairs(p) - 2 + c & strncmp(coil, 'SSV', 3) & on, 1);
        if ~isempty(i), r.tP(p, c) = S.E.t_s(i); end
    end
end
if filtMs > 0
    nf = 2*floor(filtMs/1000/median(diff(r.t))/2) + 1;
    r.y{2} = movmean(r.y{2}, nf);  r.y{3} = movmean(r.y{3}, nf);
end
end
