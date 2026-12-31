%% plot_two_runs.m - two "cycle" recordings from capture_run.m on top of each other
% One colour per run. Thin lines are the single up-and-down pairs, thick lines their mean.
% Every pair is lined up where the SSV turns on for the up switch (rail A to B); the down
% switch (rail B to A) follows on the same time axis. The event lines and the timing strip
% come from the first run; a message is printed if the second run was timed differently.

%
% Fourth panel: ideal pump torque  T = D * dp / (2*pi)  from the two mean pressures, next to
% the measured torque. dp = rail - chamber on the up switch and chamber - rail on the down
% switch, because the SSV swaps the pump ports while the shaft turns the same way. It needs
% one label with "Rail" and one with "Chamber"; otherwise the panel is left out.

%% Settings
runs      = {'20261227_001155_cycle_a_10.mat', '20261227_001303_cycle_a_10.mat'};   % or {'', ''} for the two newest
labels    = {'Chamber pressure', 'Rail pressure'};   % what the pressure sensor measured in each run above
if exist('pairRuns', 'var') && numel(pairRuns) == 2, runs = pairRuns; labels = pairLabels; end   % from capture_pair.m
                           % (the files always call it chamber_psi; not used with {'', ''})
skipPairs = 1;             % leave out this many up-and-down pairs at the start (0 = show all)
Dcc       = 0.8;           % pump displacement, cc/rev
filtMs    = 10;            % torque/current filter window in ms (0 = raw); pressure and speed stay raw
tailMax   = 0.6;           % longest time shown after the down switch's SSV off, in s
savePng   = true;          % save the figure next to the second .mat file

%% Find the files
folder = fileparts(mfilename('fullpath'));
places = {fullfile(folder, 'data'), folder, fullfile(pwd, 'data'), pwd};
if isempty(runs{1}) || isempty(runs{2})
    labels = {'', ''};                                     % unknown for files picked automatically
    names = {};  paths = {};
    for k = 1:numel(places)
        d = dir(fullfile(places{k}, '*_cycle_*.mat'));
        for j = 1:numel(d)
            if isempty(regexp(d(j).name, '^\d{8}_\d{6}_cycle_', 'once')) || any(strcmp(names, d(j).name)), continue, end
            names{end+1} = d(j).name;  paths{end+1} = fullfile(places{k}, d(j).name); %#ok<SAGROW>
        end
    end
    if numel(names) < 2, error('Found %d cycle recording(s), need two. Put their names in "runs".', numel(names)); end
    [~, order] = sort(names);                              % the names start with date and time
    runs = paths(order(end-1:end));
else
    for r = 1:2
        for k = 1:numel(places)
            if ~exist(runs{r}, 'file') && exist(fullfile(places{k}, runs{r}), 'file')
                runs{r} = fullfile(places{k}, runs{r});
            end
        end
    end
end

%% Load both runs and find their switches
R = struct('sw', {{}}, 'i1', [], 't', [], 'Y', [], 'name', '');  R(2).name = '';
for r = 1:2
    fprintf('Run %d: %s\n', r, runs{r});
    S = load(runs{r});
    t = S.P.t_s(:);
    try, c3 = S.P.torque_nm(:); l3 = 'Torque (N m)'; catch, c3 = S.P.current_a(:); l3 = 'Current (A)'; end
    nf = 2*floor(filtMs/1000 / median(diff(t)) / 2) + 1;   % window in samples, always odd
    if nf > 1, c3 = movmean(movmedian(c3, nf), nf); end    % centred, so no delay
    if ismember('rail_psi', S.P.Properties.VariableNames), pp = S.P.rail_psi(:); else, pp = S.P.chamber_psi(:); end
    
    % R(r).t = t;  R(r).Y = [pp, S.P.speed_rpm(:), c3];  R(r).l3 = l3;
    [R(r).t, iu] = unique(t);                              % sorted, repeated times removed
    Y = [pp, S.P.speed_rpm(:), c3];
    R(r).Y = Y(iu, :);  R(r).l3 = l3;
    fprintf('  %d repeated samples left out\n', numel(t) - numel(iu));
    
    et = S.E.t_s(:);  no = S.E.switch_no(:);  on = logical(S.E.on(:));
    coil = cellstr(S.E.coil);  coil = coil(:);
    isSSV = strncmp(coil, 'SSV', 3);  isPRV = strncmp(coil, 'PRV', 3);  isBYP = strncmp(coil, 'BYP', 3);
    % columns: 1 number, 2 bypass closes, 3 SSV on, 4 PRV on, 5 SSV off, 6 one if to rail B,
    %          7 old PRV coil off, 8 bypass opens again, 9 next switch starts (NaN if none)
    sw = [];
    for k = 1:max(no)
        a = et(no == k & isSSV & on);   b = et(no == k & isSSV & ~on);
        c = et(no == k & isBYP);        v = find(no == k & isPRV & on);
        if isempty(a) || isempty(b) || isempty(v) || isempty(c) || a(1) >= t(end), continue, end
        o = et(no == k & isPRV & ~on);  if isempty(o), o = et(v(1)); end
        s = et(no == k+1);              if isempty(s), s = NaN; end
        sw(end+1,:) = [k, min(c), a(1), et(v(1)), b(1), strcmp(coil{v(1)}, 'PRV_b'), ...
                       o(1), max(c), min(s)]; %#ok<SAGROW>
    end
    if size(sw, 1) < 2, error('Fewer than two switches found in %s', runs{r}); end
    i1 = find(sw(1:end-1,6) == 1 & sw(2:end,6) == 0 & diff(sw(:,1)) == 1)';   % rows of the up switches
    if isempty(i1), error('No up-and-down pair found in %s', runs{r}); end
    R(r).sw = sw;  R(r).i1 = i1(min(skipPairs, numel(i1)-1)+1:end);           % keeps at least one pair
    [~, n] = fileparts(runs{r});
    R(r).stamp = n(1:min(15, end));
    R(r).name = R(r).stamp;                                % 20261227_001155 -> 00:11:55 (2026-12-27)
    if ~isempty(regexp(n, '^\d{8}_\d{6}', 'once'))
        R(r).name = sprintf('%s:%s:%s (%s-%s-%s)', n(10:11), n(12:13), n(14:15), n(1:4), n(5:6), n(7:8));
    end
end
if ~strcmp(R(1).l3, R(2).l3), error('One run has torque and the other has current'); end

i0 = R(1).i1(1);  sw = R(1).sw;
ev = [sw(i0, 2:5); sw(i0+1, 2:5)] - sw(i0, 3);             % event times, time zero = SSV on of the up switch
xl = [min(ev(1,:)), min(sw(i0+1, 9) - sw(i0, 3), ev(2,4) + tailMax)];         % min skips a NaN
xl = xl + [-0.015 0.015]*diff(xl);
j0 = R(2).i1(1);  ev2 = [R(2).sw(j0, 2:5); R(2).sw(j0+1, 2:5)] - R(2).sw(j0, 3);
if max(abs(ev2(:) - ev(:))) > 0.002
    fprintf('NOTE: the valve timing of the two runs differs. The lines and the strip are for run 1.\n');
end

%% Every pair on the same time grid, and the mean
g = (xl(1):median(diff(R(1).t)):xl(2))';
for r = 1:2
    A = nan(numel(g), 3, numel(R(r).i1));
    for j = 1:numel(R(r).i1)
        A(:,:,j) = interp1(R(r).t - R(r).sw(R(r).i1(j), 3), R(r).Y, g);       % NaN outside the recording
    end
    ok = ~isnan(A);  B = A;  B(~ok) = 0;
    R(r).A = A;  R(r).M = sum(B, 3) ./ sum(ok, 3);
end

%% Ideal pump torque from the pressure difference
kR = find(strncmpi(labels, 'rail', 4), 1);  kC = find(strncmpi(labels, 'chamber', 7), 1);
hasT = ~isempty(kR) && ~isempty(kC);
if hasT
    dp = R(kR).M(:,1) - R(kC).M(:,1);                      % psi, rail - chamber
    down = g >= min(ev(2,:));  dp(down) = -dp(down);       % ports swapped on the down switch
    Tcalc = Dcc*1e-6/(2*pi) * dp*6894.757;                 % m^3/rad x Pa = N m
    Tmeas = (R(1).M(:,3) + R(2).M(:,3)) / 2;               % measured torque, mean of the two runs
    clipped = R(kR).M(:,1) < 1 | R(kC).M(:,1) < 1;         % a pressure reading stuck at 0
    w = [ev(1,2) ev(1,4); ev(2,2) ev(2,4)];                % SSV on .. SSV off
    fprintf('\nTorque with the SSV on (N m), %g cc/rev:\n', Dcc);
    nm = {'up', 'down'};
    for k = 1:2
        m = g >= w(k,1) & g <= w(k,2);
        fprintf('  %-5s highest: from pressure %.3f, measured %.3f;  lowest: %.3f, %.3f;  pressure at 0 for %.0f %% of it\n', ...
                nm{k}, max(Tcalc(m)), max(Tmeas(m)), min(Tcalc(m)), min(Tmeas(m)), 100*mean(clipped(m)));
    end
end
nP = 3 + hasT;                                             % number of signal panels

%% Print the main numbers of the mean curves
fprintf('\n%-6s%-28s%12s%12s%12s%12s%12s\n', '', '', 'max psi', 'min psi', 'peak rpm', 'max 3rd', 'min 3rd');
dn = {'up', 'down'};
for k = 1:2
    if k == 1, w = g >= ev(1,3) & g < min(ev(2,:)); else, w = g >= ev(2,3); end
    for r = 1:2
        M = R(r).M(w,:);  [~, q] = max(abs(M(:,2)));
        fprintf('%-6s%-28s%12.0f%12.0f%12.0f%12.3f%12.3f\n', dn{k}, R(r).name, ...
                max(M(:,1)), min(M(:,1)), M(q,2), max(M(:,3)), min(M(:,3)));
    end
end

%% Figure
cols = [37 125 224; 244 114 48] / 255;                     % run 1 blue, run 2 orange
yl = {'Pressure (psi)', 'Speed (rpm)', R(1).l3};
if nf > 1, yl{3} = {R(1).l3, sprintf('%g ms filter', filtMs)}; end
evName = {'bypass closes', 'SSV on', 'PRV on', 'SSV off'};
fig = figure('Name', ['Two runs: ' R(1).stamp ' and ' R(2).stamp], 'Color', 'w', 'Position', [150 20 1250 980]);

% Timing strip: one row per Pico setting, from the first run
spanName = {'byp_lead', 'ssv_to_prv', 'prv_dead', 'motor', 'byp_gap', 'dwell'};
span = zeros(6, 2, 2);                                     % setting, start/end, up/down
for k = 1:2
    s = R(1).sw(i0 + k - 1, :);
    span(:,:,k) = [s(2), min(s(3), s(7)); ...              % bypass closed -> first valve moves
                   s(3), s(7); ...                         % SSV shift -> PRV switch (can be < 0)
                   s(7), s(4); ...                         % old PRV coil off -> new one on
                   max(s(3), s(4)), s(5); ...              % both switched -> SSV centre
                   s(5), s(8); ...                         % SSV centre -> bypass open
                   s(8), s(9)] - R(1).sw(i0, 3);             % bypass open -> next switch
end
ms   = round(1000*(span(:,2,:) - span(:,1,:)));            % lengths in ms
show = find(any(ms ~= 0 & ~isnan(ms), 3))';                % settings of 0 ms are left out
nr   = numel(show);
ax = subplot('Position', [0.07, 0.715, 0.90, 0.09]); hold on
for x = ev(:)', plot([x x], [0.4 nr+0.6], 'k:', 'LineWidth', 0.8); end
for y = 1:nr
    for k = 1:2
        d = ms(show(y),1,k);  if isnan(d) || d == 0, continue, end
        x = sort(span(show(y),:,k));  cut = x(2) > xl(2);  x(2) = min(x(2), xl(2));   % cut: runs off the plot
        plot(x, [y y], '-', 'Color', [0.1 0.1 0.1], 'LineWidth', 1.5);
        for xe = x(1:2-cut), plot([xe xe], y + [-0.25 0.25], '-', 'Color', [0.1 0.1 0.1], 'LineWidth', 1.5); end
        if ~cut && diff(x) > 0.16*diff(xl)
            xt = mean(x);                al = 'center';
        elseif cut || x(2) + 0.16*diff(xl) > xl(2)         % no room on the right
            xt = x(1) - 0.004*diff(xl);  al = 'right';
        else
            xt = x(2) + 0.004*diff(xl);  al = 'left';
        end
        text(xt, y, sprintf(' %s = %d ms ', spanName{show(y)}, d), 'Interpreter', 'none', ...
             'FontSize', 9, 'HorizontalAlignment', al, 'BackgroundColor', 'w', 'Margin', 1);
    end
end
set(ax, 'YDir', 'reverse', 'YLim', [0.4 nr+0.6], 'XLim', xl, 'YTick', [], 'XTick', [], 'Box', 'on');
ylabel('Pico timing');
up = @(f) 0.4 - f*(nr + 0.2);                              % f strip heights above the strip
% Event names. Where two events are close, the later name is moved right and a slanted
% line leads back to its event.
[evT, order] = sort(ev(:));  evX = evT;
for e = 2:8, evX(e) = max(evT(e), evX(e-1) + 0.024*diff(xl)); end
for e = 1:8
    plot([evT(e) evX(e)], [0.4 up(0.16)], 'k:', 'LineWidth', 0.8, 'Clipping', 'off');
    text(evX(e), up(0.18), [' ' evName{ceil(order(e)/2)}], 'Rotation', 35, ...
         'FontSize', 9, 'VerticalAlignment', 'bottom');
end
dirName = {'Up: rail A to rail B', 'Down: rail B to rail A'};
for k = 1:2
    text(min(ev(k,:)), up(0.95), dirName{k}, 'FontSize', 10, 'FontWeight', 'bold', ...
         'VerticalAlignment', 'bottom');
end

% Signals: thin single pairs first, thick means on top
pitch = 0.66/nP;
for q = 1:3
    ax = [ax, subplot('Position', [0.07, 0.05 + (nP-q)*pitch, 0.90, pitch - 0.04])]; %#ok<AGROW>
    hold on; grid on
    for r = 1:2
        plot(g, squeeze(R(r).A(:,q,:)), 'Color', 1 - 0.40*(1 - cols(r,:)), 'LineWidth', 0.6);
    end
    h = [];
    for r = 1:2, h = [h, plot(g, R(r).M(:,q), 'Color', cols(r,:), 'LineWidth', 1.8)]; end %#ok<AGROW>
    yr = ylim;
    for x = ev(:)', plot([x x], yr, 'k:', 'LineWidth', 0.8); end
    ylim(yr); xlim(xl); ylabel(yl{q});
    if q == 1, hL = h; end
end
if hasT
    ax = [ax, subplot('Position', [0.07, 0.05, 0.90, pitch - 0.04])];
    hold on; grid on
    hm = plot(g, Tmeas, 'Color', [0.55 0.55 0.55], 'LineWidth', 1.8);
    hc = plot(g, Tcalc, 'Color', [106 76 226]/255, 'LineWidth', 1.8);
    yr = ylim;
    for x = ev(:)', plot([x x], yr, 'k:', 'LineWidth', 0.8); end
    ylim(yr); xlim(xl); ylabel({'Torque (N m)', 'from pressure'});
    lt = legend(ax(end), [hc hm], {sprintf('D {\\Delta}p / 2\\pi, D = %g cc/rev', Dcc), 'Measured, mean of both runs'}, ...
                'Location', 'south');
    set(lt, 'FontSize', 8);
end
xlabel('Time from SSV on of the up switch (s)'); linkaxes(ax, 'x');
legName = cell(1, 2);
for r = 1:2
    legName{r} = sprintf('Run at %s, mean of %d pairs', R(r).name, numel(R(r).i1));
    if ~isempty(labels{r})
        legName{r} = sprintf('%s (run at %s, mean of %d pairs)', labels{r}, R(r).name(1:min(8, end)), numel(R(r).i1));
    end
end
lg = legend(ax(2), hL, legName, 'NumColumns', 2);
set(lg, 'FontSize', 9, 'Position', [0.17, 0.945, 0.70, 0.024]);

%% Save
if savePng
    print(fig, fullfile(fileparts(runs{2}), [R(1).stamp '_and_' R(2).stamp '.png']), '-dpng', '-r150');
end
