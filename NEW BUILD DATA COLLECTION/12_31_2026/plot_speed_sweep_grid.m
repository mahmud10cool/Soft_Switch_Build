function plot_speed_sweep_grid(listFile)
%PLOT_SPEED_SWEEP_GRID  4 rows x one column per Maxon speed, from capture_speed_sweep.m.
%   plot_speed_sweep_grid              newest data/*_speedsweep.mat
%   plot_speed_sweep_grid(file)        that list
%
%   row 1: chamber and rail pressure       row 3: measured shaft torque (chamber and rail run)
%   row 2: shaft speed (both runs)         row 4: ideal pump torque D*dp/(2*pi) and measured torque
%
% The same signals as plot_two_runs.m: mean of the up-and-down pairs, lined up where the SSV
% turns on for the up switch (time 0). dp = rail - chamber on the up switch and chamber - rail
% on the down switch, because the SSV swaps the pump ports. Measured torque in row 4 = mean of
% the two runs. Dotted lines: SSV on and SSV off. A speed without a rail run shows only its
% chamber run. Saves <list>_grid.png.

skipPairs = 1;               % leave out this many up-and-down pairs at the start of each run
Dcc       = 0.8;             % pump displacement, cc/rev
filtMs    = 10;              % ms torque filter (0 = raw); pressure and speed stay raw
preMs     = 100;             % ms shown before the SSV turns on for the up switch
postMs    = 300;             % ms shown after the SSV turns off for the down switch
shareY    = [1 1 1 1];       % 1 = same scale for all speeds, per row; 0 = each speed its own
colW      = 210;             % pixels per column

%% Load the list
folder = fileparts(mfilename('fullpath'));
if nargin < 1 || isempty(listFile)
    d = dir(fullfile(folder, 'data', '*_speedsweep.mat'));
    if isempty(d), error('No *_speedsweep.mat in %s', fullfile(folder, 'data')); end
    [~, i] = max([d.datenum]);  listFile = fullfile(d(i).folder, d(i).name);
end
listFile = char(listFile);
L = load(listFile);  sw = L.sweep;  info = L.info;
dataDir = fileparts(listFile);
nAll = numel(sw);
sw = sw(~cellfun(@isempty, {sw.chamber_file}));
nS = numel(sw);
if nS == 0, error('No chamber runs in %s', listFile); end
if nS < nAll, fprintf('%d of %d speeds have a chamber run: drawing those.\n', nS, nAll); end

%% Figure
cols = [37 125 224; 244 114 48] / 255;                     % chamber run blue, rail run orange
cMeas = [0.55 0.55 0.55];  cCalc = [106 76 226] / 255;
yl = {'Pressure (psi)', 'Speed (rpm)', 'Torque (N m)', {'Torque (N m)', 'from pressure'}};
f = figure('Name', 'Speed sweep, one column per speed', 'Color', 'w', 'Position', [20 40 colW*nS+90 900]);
L0 = 75/(colW*nS + 90);  W = (1 - L0 - 0.008)/nS;          % left margin, column pitch
bot = 0.09;  H = (0.925 - bot)/4;                          % bottom margin, row pitch
ax = cell(4, nS);  evAll = cell(1, nS);  hP = [];  hT = [];
for k = 1:nS
    C = meanRun(fullfile(dataDir, sw(k).chamber_file), skipPairs, filtMs, preMs, postMs, []);
    Rl = [];
    if ~isempty(sw(k).rail_file)
        Rl = meanRun(fullfile(dataDir, sw(k).rail_file), skipPairs, filtMs, preMs, postMs, C.g);
    end
    g = 1000*C.g;  xl = [g(1) g(end)];
    for q = 1:4
        ax{q, k} = axes('Position', [L0 + (k-1)*W, bot + (4-q)*H, W*0.93, H*0.88]);
        hold on; grid on; box on; xlim(xl);
        if q <= 3
            if ~isempty(Rl), h2 = plot(g, Rl.M(:, q), 'Color', cols(2, :), 'LineWidth', 1.2); end
            h1 = plot(g, C.M(:, q), 'Color', cols(1, :), 'LineWidth', 1.2);
            if q == 1 && ~isempty(Rl), hP = [h1 h2];  axP = ax{q, k}; end
        elseif ~isempty(Rl)
            dp = Rl.M(:, 1) - C.M(:, 1);                   % psi, rail - chamber
            down = C.g >= C.ev(2, 1);  dp(down) = -dp(down);    % ports swapped on the down switch
            Tcalc = Dcc*1e-6/(2*pi) * dp*6894.757;         % m^3/rad x Pa = N m
            h1 = plot(g, (C.M(:, 3) + Rl.M(:, 3))/2, 'Color', cMeas, 'LineWidth', 1.4);
            h2 = plot(g, Tcalc, 'Color', cCalc, 'LineWidth', 1.2);
            hT = [h2 h1];  axT = ax{q, k};
        end
        if q == 1, title(sprintf('%d rpm', sw(k).speed_cmd)); end
        if q < 4, set(ax{q, k}, 'XTickLabel', {}); else, xlabel('Time (ms)'); end
        if k == 1, ylabel(yl{q}); end
    end
    evAll{k} = 1000*C.ev;
end

%% Scales and SSV lines
for q = 1:4
    lim = cell2mat(cellfun(@(a) ylim(a), ax(q, :)', 'UniformOutput', false));
    used = true(nS, 1);
    if q == 4, used = ~cellfun(@isempty, {sw.rail_file})'; end      % empty panels have no scale
    if ~any(used), used(:) = true; end
    for k = 1:nS
        yy = lim(k, :);
        if shareY(q), yy = [min(lim(used, 1)), max(lim(used, 2))]; end
        ylim(ax{q, k}, yy);
        if shareY(q) && k > 1, set(ax{q, k}, 'YTickLabel', {}); end
        for x = evAll{k}(:)', plot(ax{q, k}, [x x], yy, 'k:', 'LineWidth', 0.8); end
    end
    linkaxes([ax{q, :}], 'x');
end
if ~isempty(hP)
    lg = legend(axP, hP, {'Chamber run', 'Rail run'}, 'Orientation', 'horizontal');
    set(lg, 'Position', [0.30 0.008 0.16 0.028]);
end
if ~isempty(hT)
    lt = legend(axT, hT, {sprintf('D {\\Delta}p / 2\\pi, D = %g cc/rev', Dcc), 'Measured, mean of both runs'}, ...
                'Orientation', 'horizontal');
    set(lt, 'Position', [0.50 0.008 0.28 0.028]);
end

%% Save
[~, n] = fileparts(listFile);
out = fullfile(dataDir, [n '_grid.png']);
exportgraphics(f, out, 'Resolution', 200);
fprintf('%d speeds (rails A %d, B %d psi). Saved %s\n', nS, info.rail_a_psi, info.rail_b_psi, out);
end

% One recording: mean of its up-and-down pairs, time zero = SSV on of the up switch.
% g = time grid in s ([] = make one), M = [pressure, speed, torque] on it,
% ev = [SSV on, SSV off] for the up (row 1) and the down switch (row 2), first pair used.
function R = meanRun(file, skipPairs, filtMs, preMs, postMs, g)
S = load(file);
if strcmp(S.info.pressure_sensor, 'rail'), psi = S.P.rail_psi; else, psi = S.P.chamber_psi; end
t = S.P.t_s(:);  tq = S.P.torque_nm(:);
nf = 2*floor(filtMs/1000/median(diff(t))/2) + 1;           % window in samples, always odd
if nf > 1, tq = movmean(movmedian(tq, nf), nf); end        % centred, so no delay
Y = [psi(:), S.P.speed_rpm(:), tq];
[t, iu] = unique(t);  Y = Y(iu, :);                        % interp1 needs unique, sorted times
coil = cellstr(S.E.coil);  on = logical(S.E.on(:));  no = S.E.switch_no(:);
isS = strncmp(coil(:), 'SSV', 3);
nP = floor(max(no)/2);
first = min(skipPairs, nP - 1) + 1;                        % keeps at least one pair
ev = nan(2, 2, nP);
for p = first:nP
    for c = 1:2                                            % 1 = up switch, 2 = down switch
        e = no == 2*p - 2 + c & isS;
        ev(c, :, p) = [min(S.E.t_s(e & on)), min(S.E.t_s(e & ~on))];
    end
end
R.ev = ev(:, :, first) - ev(1, 1, first);
if isempty(g), g = (-preMs/1000 : median(diff(t)) : R.ev(2, 2) + postMs/1000)'; end
A = nan(numel(g), 3, nP - first + 1);
for p = first:nP, A(:, :, p - first + 1) = interp1(t - ev(1, 1, p), Y, g); end
ok = ~isnan(A);  A(~ok) = 0;
R.g = g;  R.M = sum(A, 3) ./ sum(ok, 3);                   % NaN where nothing was recorded
end
