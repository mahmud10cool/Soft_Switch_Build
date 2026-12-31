function plot_timing_sweep_mode1(listFile)
%PLOT_TIMING_SWEEP_MODE1  Overlay of the mode 1 timing sweep (capture_timing_sweep_mode1.m).
%   plot_timing_sweep_mode1              newest data/*_timingsweep_mode1.mat
%   plot_timing_sweep_mode1(file)        that list
% 3 x 2: rows chamber pressure, shaft speed, shaft torque; left the up switch, right the
% down switch of pair `pair`. One colour per timing. Every switch is lined up on its own
% SSV-on command (time 0). In the pressure row, each run's PRV command is a dotted line and
% its bypass opening a dash-dot line, in that run's colour. Signals as the sensors read them.
% Saves <list>_overlay.png.

pair   = 2;           % which up-and-down pair to draw
preMs  = 100;         % ms before SSV on
postMs = 700;         % ms after SSV on

folder = fileparts(mfilename('fullpath'));
if nargin < 1 || isempty(listFile)
    d = dir(fullfile(folder, 'data', '*_timingsweep_mode1.mat'));
    if isempty(d), error('No *_timingsweep_mode1.mat in %s', fullfile(folder, 'data')); end
    [~, i] = max([d.datenum]);  listFile = fullfile(d(i).folder, d(i).name);
end
listFile = char(listFile);
L = load(listFile);  list = L.list;  info = L.info;
dataDir = fileparts(listFile);
nR = numel(list);
if nR == 0, error('No runs in %s', listFile); end

f = figure('Name', 'Mode 1 timing sweep', 'Color', 'w', 'Position', [80 60 1200 850]);
col = turbo(nR + 2);  col = col(2:end-1, :);
lab = {'Chamber pressure (psi)', 'Shaft speed (rpm)', 'Shaft torque (N m)'};
ax = gobjects(3, 2);  h = gobjects(1, nR);
for q = 1:6, ax(q) = subplot(3, 2, q); hold on; grid on; box on; end
ax = reshape(ax, 2, 3)';                                   % ax(row, column)
names = cell(1, nR);
for k = 1:nR
    S = load(fullfile(dataDir, list(k).file));
    t = S.P.t_s;  Y = {S.P.chamber_psi, S.P.speed_rpm, S.P.torque_nm};
    coil = cellstr(S.E.coil);  on = logical(S.E.on);  no = S.E.switch_no;
    names{k} = sprintf('ssv\\_to\\_prv %d, prv\\_to\\_byp %d ms', list(k).ssv_to_prv, list(k).prv_to_byp);
    for c = 1:2                                            % 1 = to rail B (first of the pair), 2 = to rail A
        n = 2*pair - 2 + c;
        iOn = find(no == n & strncmp(coil, 'SSV', 3) & on, 1);
        if isempty(iOn), continue, end
        t0 = S.E.t_s(iOn);
        iPrv = find(no == n & strncmp(coil, 'PRV', 3) & on, 1);
        iByp = find(no == n & strncmp(coil, 'BYP', 3) & on & S.E.t_s > t0, 1, 'last');
        m = t >= t0 - preMs/1000 & t <= t0 + postMs/1000;
        for r = 1:3
            hl = plot(ax(r, c), 1000*(t(m) - t0), Y{r}(m), 'Color', col(k, :), 'LineWidth', 1.2);
        end
        if c == 1, h(k) = hl; end
        if ~isempty(iPrv), xline(ax(1, c), 1000*(S.E.t_s(iPrv) - t0), ':', 'Color', col(k, :), 'LineWidth', 1.2); end
        if ~isempty(iByp), xline(ax(1, c), 1000*(S.E.t_s(iByp) - t0), '-.', 'Color', col(k, :), 'LineWidth', 1); end
    end
end
for c = 1:2
    for r = 1:3
        xline(ax(r, c), 0, 'k:');  xlim(ax(r, c), [-preMs postMs]);
        if c == 1, ylabel(ax(r, c), lab{r}); end
    end
    for rail = [info.rail_a_psi info.rail_b_psi], yline(ax(1, c), rail, '--', 'Color', [0.5 0.5 0.5]); end
    xlabel(ax(3, c), 'Time after SSV on (ms)');
end
for r = 1:3                                                % same scale left and right
    y1 = ylim(ax(r, 1));  y2 = ylim(ax(r, 2));  yy = [min(y1(1), y2(1)), max(y1(2), y2(2))];
    ylim(ax(r, 1), yy);  ylim(ax(r, 2), yy);
end
title(ax(1, 1), sprintf('Mode 1, switch to rail B (pair %d), Maxon %d rpm', pair, info.rpm_cmd));
title(ax(1, 2), sprintf('Mode 1, switch to rail A (pair %d). Dotted: PRV command, dash-dot: bypass opens', pair));
ok = isgraphics(h);
lg = legend(ax(3, 2), h(ok), names(ok), 'Location', 'southoutside', 'Orientation', 'horizontal');
set(lg, 'Position', [0.13 0.005 0.775 0.03]);
[~, n] = fileparts(listFile);
exportgraphics(f, fullfile(dataDir, [n '_overlay.png']), 'Resolution', 150);
fprintf('Saved %s_overlay.png\n', n);
end
