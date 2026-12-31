%% plot_4x2.m - regular soft switching (Mode 2) next to precompression / decompression (Mode 1)
%
% Layout: 4 rows x 2 columns
%   left column  = Mode 2, right column = Mode 1
%   row 1 pressure, row 2 speed, row 3 measured torque, row 4 torque from pressure D*dp/(2*pi)
%
% There is one pressure sensor, so each mode was run twice: once with the sensor on the chamber
% and once with it on the rail. Speed and torque were recorded in both runs.
%
% Each run has 10 switches = 5 up-and-down pairs. All pairs are lined up at the moment the SSV
% turns on for the up switch (time 0). Thin lines = single pairs, thick lines = their mean.

%% Settings
% One row per mode: {chamber run, rail run}
runs = {'20261229_144943_cycle_a_10_auto_A504_B1516psi_-595rpm.mat', ...          % Mode 2: chamber
        '20261229_145107_cycle_a_10_rail_A504_B1516psi_-598rpm.mat'; ...          %         rail
        '20261229_152454_precomp_a_10_chamber_A495_B1513psi_-541rpm.mat', ...     % Mode 1: chamber
        '20261229_152559_precomp_a_10_rail_A495_B1513psi_-546rpm.mat'};           %         rail
colTitle   = {'Regular Soft Switching (Mode 2)', 'Precompression / Decompression (Mode 1)'};
skipPairs  = 1;       % leave out this many up-and-down pairs at the start (the first can differ)
Dcc        = 0.8;     % pump displacement, cc/rev
filtMs     = 10;      % torque filter window, ms (0 = raw); pressure and speed are not filtered
ssvCloseMs = 72;      % delay from the SSV off command until the pump is really unloaded, ms
tailS      = 0.45;    % time shown after the down switch's SSV off, s
savePng    = true;    % save the figure in the data folder

%% Load the runs and average the up-and-down pairs
% Index c = column (1 = Mode 2, 2 = Mode 1), index r = run (1 = chamber, 2 = rail)
folder = fullfile(fileparts(mfilename('fullpath')), 'data');   % "data" folder next to this script
A     = cell(2, 2);   % A{c,r}: every pair,  size = time x 3 signals x pairs
M     = cell(2, 2);   % M{c,r}: mean of the pairs, size = time x 3 (pressure, speed, torque)
ev    = cell(1, 2);   % ev{c}: valve command times, row 1 = up switch, row 2 = down switch
Tcalc = cell(1, 2);   % torque calculated from the pressure difference
Tmeas = cell(1, 2);   % measured torque, mean of the chamber run and the rail run
g = (-0.08:0.001:2.5)';                                    % common time grid, s (0 = SSV on, up switch)

for c = 1:2
    for r = 1:2
        % --- Signals: P holds the recorded data, E the valve coil events ---
        S  = load(fullfile(folder, runs{c,r}));
        t  = S.P.t_s(:);
        if r == 1, p = S.P.chamber_psi(:); else, p = S.P.rail_psi(:); end
        T  = S.P.torque_nm(:);

        % Filter the torque: the median removes spikes, the mean smooths. Both windows are
        % centred, so the signal is not delayed.
        nf = 2*floor(filtMs/1000 / median(diff(t)) / 2) + 1;        % window in samples, always odd
        if nf > 1, T = movmean(movmedian(T, nf), nf); end
        Y  = [p, S.P.speed_rpm(:), T];                              % columns: pressure, speed, torque

        % --- Valve command times of every switch ---
        et = S.E.t_s(:);  no = S.E.switch_no(:);  on = logical(S.E.on(:));   % time, switch number, on/off
        coil  = cellstr(S.E.coil);  coil = coil(:);                 % coil name, e.g. SSV_a, PRV_b, BYP_M1
        isSSV = strncmp(coil, 'SSV', 3);  isBYP = strncmp(coil, 'BYP', 3);
        n  = max(no);                                               % number of switches
        te = nan(n, 4);                   % columns: bypass closes, SSV on, PRV on, SSV off
        toB = false(n, 1);                % true if the switch goes to rail B (an up switch)
        for k = 1:n
            iPrv = find(no == k & strncmp(coil, 'PRV', 3) & on, 1);
            te(k,:) = [min(et(no == k & isBYP)), min(et(no == k & isSSV & on)), ...
                       et(iPrv), min(et(no == k & isSSV & ~on))];
            toB(k) = strcmp(coil{iPrv}, 'PRV_b');
        end

        % --- Line up the pairs and average them ---
        up = find(toB(1:end-1) & ~toB(2:end));             % up switches followed by a down switch
        up = up(min(skipPairs, numel(up)-1)+1:end);        % drop the first pairs, keep at least one
        B  = nan(numel(g), 3, numel(up));
        for j = 1:numel(up)
            % shift this pair so its SSV on is at 0, then read it at the times in g
            B(:,:,j) = interp1(t - te(up(j),2), Y, g);     % NaN outside the recording
        end
        ok = ~isnan(B);  B0 = B;  B0(~ok) = 0;             % mean that ignores the NaNs
        A{c,r} = B;  M{c,r} = sum(B0, 3) ./ sum(ok, 3);

        % Event times for the dotted lines, from the first pair used in the chamber run
        if r == 1, ev{c} = [te(up(1),:); te(up(1)+1,:)] - te(up(1),2); end
    end

    % --- Ideal pump torque from the pressure difference, T = D*dp/(2*pi) ---
    % The SSV swaps the pump ports between up and down while the shaft turns the same way, so
    % dp = rail - chamber going up and chamber - rail going down.
    % Negative torque = the motor drives the pump, positive = the pressure drives the pump.
    e  = ev{c};
    dp = M{c,2}(:,1) - M{c,1}(:,1);                        % psi, rail - chamber
    dn = g >= e(2,1);  dp(dn) = -dp(dn);                   % change the sign from the down switch on
    Tc = Dcc*1e-6/(2*pi) * dp*6894.757;                    % (m^3/rad) x Pa = N m; 1 psi = 6894.757 Pa

    % The pump sees this pressure difference only while the SSV is open. The rest is set to 0.
    loaded = (g >= e(1,2) & g <= e(1,4) + ssvCloseMs/1000) | ...    % up:   SSV on .. really closed
             (g >= e(2,2) & g <= e(2,4) + ssvCloseMs/1000);         % down: SSV on .. really closed
    Tc(~loaded) = 0;
    Tcalc{c} = Tc;
    Tmeas{c} = (M{c,1}(:,3) + M{c,2}(:,3)) / 2;
end

%% Figure settings
cols   = [37 125 224; 244 114 48] / 255;                   % chamber run blue, rail run orange
gray   = [0.55 0.55 0.55];  purple = [106 76 226] / 255;   % measured and calculated torque in row 4
yl     = {'Pressure (psi)', 'Speed (rpm)', {'Torque (N m)', sprintf('%g ms filter', filtMs)}, ...
          {'Torque (N m)', 'from pressure'}};              % y-label of each row
evName = {'bypass closes', 'SSV on', 'PRV on', 'SSV off'}; % same order as the columns of ev
xl     = [-0.08, max(ev{1}(2,4), ev{2}(2,4)) + tailS];     % same time range in both columns

% Legend text and position of each row (positions chosen so that no curve is covered)
legName = {{'Chamber', 'Rail'}, ...                        % row 1: what the sensor measured
           {'Chamber run', 'Rail run'}, ...                % row 2: same signal, two runs
           {'Chamber run', 'Rail run'}, ...                % row 3: same signal, two runs
           {'Measured', 'D {\Delta}p / 2\pi'}};             % row 4: measured = mean of both runs
legLoc  = {'northeast', 'northeast', 'southeast', 'southeast'};

% Position of the panels, as fractions of the figure
left = [0.065 0.555];                                      % left edge of each column
bot  = [0.675 0.465 0.255 0.045];                          % bottom edge of each row
wid  = 0.42;  hgt = 0.165;                                 % width and height of a panel

%% Draw the curves
fig = figure('Name', 'Mode 2 and Mode 1', 'Color', 'w', 'Position', [50 20 1500 980]);
ax  = cell(4, 2);                                          % axes handles, ax{row, column}
hL  = cell(4, 2);                                          % handles of the thick lines, for the legends
for c = 1:2
    for q = 1:4
        ax{q,c} = axes('Position', [left(c) bot(q) wid hgt]);  hold on;  grid on
        if q < 4                                           % rows 1-3: pressure, speed, torque
            for r = 1:2                                    % thin, lighter lines: every single pair
                plot(g, squeeze(A{c,r}(:,q,:)), 'Color', 1 - 0.40*(1 - cols(r,:)), 'LineWidth', 0.6);
            end
            h1 = plot(g, M{c,1}(:,q), 'Color', cols(1,:), 'LineWidth', 1.8);   % thick: mean, chamber run
            h2 = plot(g, M{c,2}(:,q), 'Color', cols(2,:), 'LineWidth', 1.8);   % thick: mean, rail run
        else                                               % row 4: measured and calculated torque
            h1 = plot(g, Tmeas{c}, 'Color', gray,   'LineWidth', 1.8);
            h2 = plot(g, Tcalc{c}, 'Color', purple, 'LineWidth', 1.8);
        end
        hL{q,c} = [h1 h2];                                 % only these two lines go in the legend
        xlim(xl);
        if c == 1, ylabel(yl{q}); end                      % y-labels on the left column only
        if q == 4, xlabel('Time from SSV on of the up switch (s)'); end
    end
end

%% Same y-range in both columns, then the dotted event lines
for q = 1:4
    y1 = get(ax{q,1}, 'YLim');  y2 = get(ax{q,2}, 'YLim');
    yr = [min(y1(1), y2(1)), max(y1(2), y2(2))];           % range that fits both modes
    for c = 1:2
        set(ax{q,c}, 'YLim', yr);
        for x = ev{c}(:)'                                  % one vertical line per valve command
            plot(ax{q,c}, [x x], yr, 'k:', 'LineWidth', 0.8, 'HandleVisibility', 'off');
        end
    end
end

%% Event names, switch direction and column titles above the pressure panels
% These are placed in the coordinates of the top panel, at heights above its upper limit yr(2).
for c = 1:2
    yr = get(ax{1,c}, 'YLim');  dy = diff(yr);

    % Events close together would overprint, so each name is moved right until there is room.
    % A slanted dotted line leads from the name back to its event.
    [evT, order] = sort(ev{c}(:));  evX = evT;             % evT = event time, evX = position of its name
    for k = 2:8, evX(k) = max(evT(k), evX(k-1) + 0.04*diff(xl)); end
    for k = 1:8
        plot(ax{1,c}, [evT(k) evX(k)], yr(2) + [0 0.07]*dy, 'k:', 'LineWidth', 0.8, ...
             'Clipping', 'off', 'HandleVisibility', 'off');
        % ev has 2 rows, so ceil(order/2) gives the column = which event it is
        text(evX(k), yr(2) + 0.08*dy, [' ' evName{ceil(order(k)/2)}], 'Parent', ax{1,c}, ...
             'Rotation', 40, 'FontSize', 9, 'VerticalAlignment', 'bottom');
    end
    set(ax{1,c}, 'YLim', yr, 'XLim', xl);                  % undo any rescaling from the lines above

    dirName = {'Up: rail A to rail B', 'Down: rail B to rail A'};
    for k = 1:2
        text(ev{c}(k,1), yr(2) + 0.62*dy, dirName{k}, 'Parent', ax{1,c}, 'FontSize', 10, 'FontWeight', 'bold');
    end
    text(mean(xl), yr(2) + 0.80*dy, colTitle{c}, 'Parent', ax{1,c}, 'FontSize', 13, ...
         'FontWeight', 'bold', 'HorizontalAlignment', 'center');
end

%% Legends on all panels
for c = 1:2
    for q = 1:4
        legend(ax{q,c}, hL{q,c}, legName{q}, 'Location', legLoc{q}, 'FontSize', 8);
    end
end
linkaxes([ax{:}], 'x');                                    % zooming in time moves all panels together

%% Save
if savePng, print(fig, fullfile(folder, 'mode2_vs_mode1.png'), '-dpng', '-r200'); end