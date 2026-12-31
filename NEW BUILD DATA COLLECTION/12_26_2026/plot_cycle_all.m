%% plot_cycle_all.m - all four figures: plot a "cycle" recording from capture_run.m, one legend entry per switch
% Figure 1: the whole run in one colour, with a coloured vertical line at every valve event
%           (colour = event, see its legend). Switch numbers are along the top.
% Figure 2: the switches laid on top of each other, A->B on the left, B->A on the right.
% Figure 3: one switch up and the next one down, on one continuous time axis.
% Figure 4: every up-and-down pair like figure 3, laid on top of each other.
% "Start time" of a switch = the moment its SSV coil turns ON, in seconds from SYNC.
% Only switches that are inside the recorded data are drawn.

%% Settings
matFile  = '20261223_011347_cycle_a_10.mat';   % asks for a file if this is not found
preT     = 0.4;            % s shown before the SSV turns on (figure 2)
postT    = 1.6;            % s shown after it
pairFrom = 3;              % figure 3 shows this switch and the next one (odd = up first)
savePng  = true;           % save both figures next to the .mat file

%% Load
folder = fileparts(mfilename('fullpath'));
f = char(matFile);
if ~exist(f, 'file'), f = fullfile(folder, 'data', char(matFile)); end
if ~exist(f, 'file')
    [n, p] = uigetfile('*.mat', 'Pick a cycle recording');
    if isequal(n, 0), return, end
    f = fullfile(p, n);
end
S = load(f);
t  = S.P.t_s(:);
if any(strcmp(S.P.Properties.VariableNames, 'torque_nm')), c3 = S.P.torque_nm(:); l3 = 'Torque (N m)'; else, c3 = S.P.current_a(:); l3 = 'Current (A)'; end   % torque since 2026-12-27
Y  = [S.P.chamber_psi(:), S.P.speed_rpm(:), c3];
yl = {'Chamber (psi)', 'Speed (rpm)', l3};
et = S.E.t_s(:);  no = S.E.switch_no(:);  on = logical(S.E.on(:));
coil = cellstr(S.E.coil);  coil = coil(:);

%% Find the switches
isSSV = strncmp(coil, 'SSV', 3);  isPRV = strncmp(coil, 'PRV', 3);
isBYP = strncmp(coil, 'BYP', 3);
sw = [];                                % [number, bypass closes, SSV on, PRV on, SSV off, 1 if to B]
for k = 1:max(no)
    a = et(no == k & isSSV & on);   b = et(no == k & isSSV & ~on);
    r = find(no == k & isPRV & on); c = et(no == k & isBYP);
    if isempty(a) || isempty(b) || isempty(r) || isempty(c), continue, end
    if a(1) >= t(end), continue, end    % happened after the data stops
    sw(end+1,:) = [k, min(c), a(1), et(r(1)), b(1), strcmp(coil{r(1)}, 'PRV_b')]; %#ok<SAGROW>
end
nSw = size(sw, 1);
if nSw == 0, error('No complete switch found in %s', f); end
fprintf('%d of %d switches are inside the recorded %.2f s\n', nSw, max(no), t(end));

cols = [ 37 125 224; 244 114  48;   0 184 148; 242 166   0; ...
        238 127 172;   0 138  23; 106  76 226; 236  70  71] / 255;
col = @(k) cols(mod(k-1, 8) + 1, :);
names = cell(nSw, 1);
for k = 1:nSw
    if sw(k,6), d = 'A to B'; else, d = 'B to A'; end
    names{k} = sprintf('#%d  %s, %.2f s', sw(k,1), d, sw(k,3));
end

evName  = {'bypass closes', 'SSV on', 'PRV on', 'SSV off'};
evCol   = [242 166 0; 37 125 224; 0 138 23; 236 70 71] / 255;   % event colours in figure 1

%% Figure 1: whole run
fig1 = figure('Name', 'Whole cycle', 'Color', 'w', 'Position', [60 60 1250 800]);
ax = [];
for q = 1:3
    ax = [ax, subplot('Position', [0.07, 0.68 - (q-1)*0.30, 0.78, 0.25])]; %#ok<AGROW>
    hold on; grid on
    hs = plot(t, Y(:,q));  yr = ylim;  delete(hs);  % only to get the axis limits
    he = [];
    for e = 1:4                                    % this event in every switch
        x = [sw(:,1+e), sw(:,1+e), nan(nSw,1)]';  y = repmat([yr, NaN]', 1, nSw);
        he = [he, plot(x(:), y(:), '-', 'Color', evCol(e,:), 'LineWidth', 1.2)]; %#ok<AGROW>
    end
    plot(t, Y(:,q), 'Color', [0.1 0.1 0.1], 'LineWidth', 0.7);   % signal in front of the lines
    ylim(yr); xlim([0 ceil(t(end))]); ylabel(yl{q});
    if q == 1
        for k = 1:nSw
            if sw(k,6), d = 'A to B'; else, d = 'B to A'; end
            text(sw(k,2), yr(2) + 0.03*diff(yr), sprintf('#%d\n%s', sw(k,1), d), ...
                 'FontSize', 9, 'VerticalAlignment', 'bottom');
        end
        lg = legend(he, evName); set(lg, 'Position', [0.865 0.76 0.125 0.17]);
    end
end
xlabel('Time from SYNC (s)'); linkaxes(ax, 'x');

%% Figure 2: switches overlaid
fig2 = figure('Name', 'Switches overlaid', 'Color', 'w', 'Position', [90 40 1250 860]);
dirName = {'Rail A to rail B', 'Rail B to rail A'};
ax = [];
for g = 1:2
    idx = find(sw(:,6) == (g == 1))';
    if isempty(idx), continue, end
    for q = 1:3
        ax = [ax, subplot('Position', [0.07 + (g-1)*0.48, 0.67 - (q-1)*0.295, 0.43, 0.24])]; %#ok<AGROW>
        hold on; grid on
        h = [];
        for j = 1:numel(idx)
            k = idx(j);  m = t >= sw(k,3) - preT & t <= sw(k,3) + postT;
            h = [h, plot(t(m) - sw(k,3), Y(m,q), 'Color', col(sw(k,1)), 'LineWidth', 0.9)]; %#ok<AGROW>
        end
        xlim([-preT postT]);
        if q == 1, yr = [0 2300]; elseif q == 2, yr = [-2250 500]; else, yr = [-0.5 0.6]; end
        yr = [min(yr(1), min(Y(:,q))), max(yr(2), max(Y(:,q)))];  ylim(yr);
        for e = 1:4                                % valve events, from the first switch shown
            x = sw(idx(1), 1+e) - sw(idx(1), 3);
            plot([x x], yr, 'k:', 'LineWidth', 0.8);
            if q == 1
                text(x, yr(2), [' ' evName{e}], 'Rotation', 35, 'FontSize', 8, ...
                     'VerticalAlignment', 'bottom');
            end
        end
        ylabel(yl{q});
        if q == 1
            if g == 1, loc = 'southeast'; else, loc = 'northeast'; end
            lg = legend(h, names(idx), 'Location', loc);
            text(0.5*(postT - preT), yr(2) + 0.30*diff(yr), dirName{g}, 'FontWeight', 'bold', ...
                 'HorizontalAlignment', 'center');
        end
    end
    xlabel('Time from SSV on (s)');
end
linkaxes(ax, 'x');

%% Figure 3: one switch up and the next one down
fig3 = [];
i1 = find(sw(:,1) == pairFrom);  i2 = find(sw(:,1) == pairFrom + 1);
if isempty(i1) || isempty(i2)
    fprintf('Figure 3 skipped: switches %d and %d are not both in the data\n', pairFrom, pairFrom+1);
else
    pr = sw([i1 i2], :);  t0 = pr(1,3);            % time zero = SSV on of the first switch
    xl = [pr(1,2) - 0.4, min(pr(2,5) + 0.6, t(end))] - t0;
    m  = t - t0 >= xl(1) & t - t0 <= xl(2);
    fig3 = figure('Name', 'One switch up and down', 'Color', 'w', 'Position', [120 50 1250 800]);
    ax = [];
    for q = 1:3
        ax = [ax, subplot('Position', [0.07, 0.63 - (q-1)*0.28, 0.78, 0.23])]; %#ok<AGROW>
        hold on; grid on
        hs = plot(t(m) - t0, Y(m,q));  yr = ylim;  delete(hs);  % only to get the axis limits
        he = [];
        for e = 1:4
            x = [pr(:,1+e), pr(:,1+e), nan(2,1)]' - t0;  y = repmat([yr, NaN]', 1, 2);
            he = [he, plot(x(:), y(:), '-', 'Color', evCol(e,:), 'LineWidth', 1.4)]; %#ok<AGROW>
        end
        plot(t(m) - t0, Y(m,q), 'Color', [0.1 0.1 0.1], 'LineWidth', 1);
        ylim(yr); xlim(xl); ylabel(yl{q});
        if q == 1
            for k = 1:2
                if pr(k,6), d = 'A to B'; else, d = 'B to A'; end
                for e = 1:4                        % event names above their lines
                    text(pr(k,1+e) - t0, yr(2) + 0.02*diff(yr), [' ' evName{e}], 'Rotation', 35, ...
                         'FontSize', 9, 'VerticalAlignment', 'bottom');
                end
                text(pr(k,2) - t0, yr(2) + 0.36*diff(yr), ...
                     sprintf('#%d  %s, SSV on at %.2f s', pr(k,1), d, pr(k,3)), ...
                     'FontSize', 10, 'FontWeight', 'bold', 'VerticalAlignment', 'bottom');
            end
            lg = legend(he, evName); set(lg, 'Position', [0.865 0.70 0.125 0.16]);
        end
    end
    xlabel(sprintf('Time from SSV on of switch #%d (s)', pr(1,1))); linkaxes(ax, 'x');
end

%% Figure 4: all up-and-down pairs overlaid
fig4 = [];
i1 = find(sw(1:end-1,6) == 1 & sw(2:end,6) == 0 & diff(sw(:,1)) == 1)';   % rows of the up switches
if ~isempty(i1)
    fig4 = figure('Name', 'Up and down, all pairs overlaid', 'Color', 'w', 'Position', [150 60 1250 800]);
    ev = [sw(i1(1), 2:5); sw(i1(1)+1, 2:5)] - sw(i1(1), 3);    % event times of the first pair
    xl = [ev(1,1) - 0.4, ev(2,4) + 0.6];
    pairName = cell(numel(i1), 1);
    for j = 1:numel(i1)
        pairName{j} = sprintf('#%d up %.2f s, #%d down %.2f s', ...
                              sw(i1(j),1), sw(i1(j),3), sw(i1(j)+1,1), sw(i1(j)+1,3));
    end
    ax = [];
    for q = 1:3
        ax = [ax, subplot('Position', [0.07, 0.63 - (q-1)*0.28, 0.90, 0.23])]; %#ok<AGROW>
        hold on; grid on
        h = [];
        for j = 1:numel(i1)
            tj = t - sw(i1(j), 3);  m = tj >= xl(1) & tj <= xl(2);
            h = [h, plot(tj(m), Y(m,q), 'Color', col(j), 'LineWidth', 0.9)]; %#ok<AGROW>
        end
        yr = ylim;
        for x = ev(:)', plot([x x], yr, 'k:', 'LineWidth', 0.8); end
        ylim(yr); xlim(xl); ylabel(yl{q});
        if q == 1
            for k = 1:2
                for e = 1:4
                    text(ev(k,e), yr(2) + 0.02*diff(yr), [' ' evName{e}], 'Rotation', 35, ...
                         'FontSize', 9, 'VerticalAlignment', 'bottom');
                end
            end
            text(ev(1,1), yr(2) + 0.36*diff(yr), 'Up: rail A to rail B', ...
                 'FontSize', 10, 'FontWeight', 'bold', 'VerticalAlignment', 'bottom');
            text(ev(2,1), yr(2) + 0.36*diff(yr), 'Down: rail B to rail A', ...
                 'FontSize', 10, 'FontWeight', 'bold', 'VerticalAlignment', 'bottom');
            lg = legend(h, pairName); set(lg, 'Position', [0.44 0.66 0.21 0.105]);
        end
    end
    xlabel('Time from SSV on of the up switch (s)'); linkaxes(ax, 'x');
end

%% Save
if savePng
    [p, n] = fileparts(f);
    print(fig1, fullfile(p, [n '_whole_cycle.png']), '-dpng', '-r150');
    print(fig2, fullfile(p, [n '_overlay.png']), '-dpng', '-r150');
    if ~isempty(fig3), print(fig3, fullfile(p, [n '_up_down.png']), '-dpng', '-r150'); end
    if ~isempty(fig4), print(fig4, fullfile(p, [n '_up_down_overlay.png']), '-dpng', '-r150'); end
end
