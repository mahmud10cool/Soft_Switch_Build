%% plot_soft_vs_direct.m - soft and direct switches from one capture_run.m run, on top of each other
% capture_run.m with nDirect > 0 saves two files with the same time stamp:
%   <stamp>_cycle_<rail>_<n>.mat (soft)  and  <stamp>_directs_<rail>_<n>.mat (direct).
% Left to right: one up switch (rail A to B), then one down switch (rail B to A).
% Both kinds are lined up where the new PRV coil turns ON, separately for up and for down,
% because the wait between two direct switches comes from the PC and is not exact.
% Thin lines are the single switches, thick lines their mean.
% A direct curve starts at PRV on (its log starts there) and stops when its log ends, so
% there is a gap in it before the down switch. Nothing is filled in.

%% Settings
stamp     = '';            % '' = newest run that has both files, or e.g. '20261223_234500'
skipPairs = 1;             % leave out this many up and down switches at the start (0 = none)
filtMs    = 25;            % torque/current filter window in ms (0 = raw); pressure and speed stay raw
tailMax   = 0.6;           % longest time shown after the down switch's SSV off, in s
savePng   = true;          % save the figure next to the .mat files

%% Find the two files
folder = fileparts(mfilename('fullpath'));
places = {fullfile(folder, 'data'), folder, fullfile(pwd, 'data'), pwd};
want = char(stamp);  best = '';  fSoft = '';  fDir = '';
for k = 1:numel(places)
    d = dir(fullfile(places{k}, '*_directs_*.mat'));
    for j = 1:numel(d)
        st = regexp(d(j).name, '^\d{8}_\d{6}(?=_directs_)', 'match', 'once');
        if isempty(st) || (~isempty(want) && ~strcmp(st, want)), continue, end
        c = dir(fullfile(places{k}, [st '_cycle_*.mat']));
        both = sort({best, st});
        if isempty(c) || strcmp(st, best) || ~strcmp(both{2}, st), continue, end
        best = st;  fSoft = fullfile(places{k}, c(1).name);  fDir = fullfile(places{k}, d(j).name);
    end
end
if isempty(best)
    fprintf('No run with both a _cycle_ and a _directs_ file found. Pick the two files.\n');
    [n, p] = uigetfile('*_cycle_*.mat', 'Pick the SOFT recording (_cycle_)');
    if isequal(n, 0), return, end
    fSoft = fullfile(p, n);
    [n, p] = uigetfile(fullfile(p, '*_directs_*.mat'), 'Pick the DIRECT recording (_directs_)');
    if isequal(n, 0), return, end
    fDir = fullfile(p, n);
end
fprintf('Soft:   %s\nDirect: %s\n', fSoft, fDir);

%% Soft switches
S = load(fSoft);
t  = S.P.t_s(:);
if any(strcmp(S.P.Properties.VariableNames, 'torque_nm')), c3 = S.P.torque_nm(:); l3 = 'Torque (N m)'; else, c3 = S.P.current_a(:); l3 = 'Current (A)'; end   % torque since 2026-12-27
Y  = [S.P.chamber_psi(:), S.P.speed_rpm(:), c3];
nf = 2*floor(filtMs/1000 / median(diff(t)) / 2) + 1;       % current filter window in samples, odd
if nf > 1, Y(:,3) = movmean(movmedian(Y(:,3), nf), nf); end
et = S.E.t_s(:);  no = S.E.switch_no(:);  on = logical(S.E.on(:));
coil = cellstr(S.E.coil);  coil = coil(:);
isSSV = strncmp(coil, 'SSV', 3);  isPRV = strncmp(coil, 'PRV', 3);  isBYP = strncmp(coil, 'BYP', 3);
% columns: 1 number, 2 bypass closes, 3 SSV on, 4 PRV on, 5 SSV off, 6 one if to rail B,
%          7 old PRV coil off, 8 bypass opens again, 9 next switch starts (NaN if none)
sw = [];
for k = 1:max(no)
    a = et(no == k & isSSV & on);   b = et(no == k & isSSV & ~on);
    r = find(no == k & isPRV & on); c = et(no == k & isBYP);
    if isempty(a) || isempty(b) || isempty(r) || isempty(c), continue, end
    if et(r(1)) >= t(end), continue, end                   % happened after the data stops
    o = et(no == k & isPRV & ~on);      if isempty(o), o = et(r(1)); end
    s = et(no == k+1);                  if isempty(s), s = NaN; end
    sw(end+1,:) = [k, min(c), a(1), et(r(1)), b(1), strcmp(coil{r(1)}, 'PRV_b'), ...
                   o(1), max(c), min(s)]; %#ok<SAGROW>
end
if size(sw, 1) < 2, error('Fewer than two soft switches found in %s', fSoft); end
i1 = find(sw(1:end-1,6) == 1 & sw(2:end,6) == 0 & diff(sw(:,1)) == 1)';   % rows of the up switches
if isempty(i1), error('No up-and-down pair found in %s', fSoft); end
i1 = i1(min(skipPairs, numel(i1)-1)+1:end);                % always keeps at least one pair

t0 = sw(i1(1), 4);                                         % time zero: PRV on of the up switch
ev = [sw(i1(1), 2:5); sw(i1(1)+1, 2:5)] - t0;              % valve events of the soft pair
xDown = ev(2,3);                                           % PRV on of the down switch
xl = [min(ev(1,:)), min(sw(i1(1)+1, 9) - t0, ev(2,4) + tailMax)];     % min skips a NaN (no next switch)
xl = xl + [-0.015 0.015]*diff(xl);

%% Direct switches
D = load(fDir);
dt = D.P.t_s(:);  dn = D.P.switch_no(:);
if any(strcmp(D.P.Properties.VariableNames, 'torque_nm')), d3 = D.P.torque_nm(:); l3d = 'Torque (N m)'; else, d3 = D.P.current_a(:); l3d = 'Current (A)'; end   % torque since 2026-12-27
DY = [D.P.chamber_psi(:), D.P.speed_rpm(:), d3];
de = D.E.t_s(:);  den = D.E.switch_no(:);  don = logical(D.E.on(:));
dcoil = cellstr(D.E.coil);  dcoil = dcoil(:);
dsw = [];                                                  % [number, PRV on, 1 if to rail B]
for k = 1:max(dn)                                          % 0 = the move to the start rail
    r = find(den == k & strncmp(dcoil, 'PRV', 3) & don);  m = dn == k;
    if isempty(r) || nnz(m) < 10, continue, end
    dsw(end+1,:) = [k, de(r(1)), strcmp(dcoil{r(1)}, 'PRV_b')]; %#ok<SAGROW>
    if nf > 1, DY(m,3) = movmean(movmedian(DY(m,3), nf), nf); end      % each log on its own
end
if isempty(dsw), error('No direct switch with data found in %s', fDir); end
dUp = find(dsw(:,3) == 1)';  dDown = find(dsw(:,3) == 0)';
if isempty(dUp) || isempty(dDown), error('The direct file needs at least one up and one down switch'); end
dUp   = dUp(min(skipPairs, numel(dUp)-1)+1:end);
dDown = dDown(min(skipPairs, numel(dDown)-1)+1:end);
fprintf('Shown: %d soft pairs, %d direct up and %d direct down switches\n', ...
        numel(i1), numel(dUp), numel(dDown));

%% Put every curve on the same time grid
g = (xl(1):median(diff(t)):xl(2))';
soft = nan(numel(g), 3, numel(i1));
for j = 1:numel(i1)
    soft(:,:,j) = interp1(t - sw(i1(j), 4), Y, g);         % NaN outside the recording
end
dirU = nan(numel(g), 3, numel(dUp));  dirD = nan(numel(g), 3, numel(dDown));
for j = 1:numel(dUp)
    m = dn == dsw(dUp(j), 1);
    dirU(:,:,j) = interp1(dt(m) - dsw(dUp(j), 2), DY(m,:), g);
end
for j = 1:numel(dDown)
    m = dn == dsw(dDown(j), 1);
    dirD(:,:,j) = interp1(dt(m) - dsw(dDown(j), 2) + xDown, DY(m,:), g);
end
dirU(g >= min(ev(2,:)), :, :) = NaN;                       % the up curves end where the down part starts
ok = ~isnan(soft);  A = soft;  A(~ok) = 0;  mS = sum(A, 3) ./ sum(ok, 3);
ok = ~isnan(dirU);  A = dirU;  A(~ok) = 0;  mU = sum(A, 3) ./ sum(ok, 3);
ok = ~isnan(dirD);  A = dirD;  A(~ok) = 0;  mD = sum(A, 3) ./ sum(ok, 3);

%% Print the main differences (from the mean curves)
isUp = g < min(ev(2,:));
fprintf('\n%-6s %-7s %14s %14s %16s\n', '', '', 'highest psi', 'lowest psi', 'peak speed rpm');
nm = {'up', 'down'};
for k = 1:2
    if k == 1, w = isUp & g >= 0; else, w = g >= xDown; end
    M = {mS(w,:), []};
    if k == 1, M{2} = mU(w,:); else, M{2} = mD(w,:); end
    lab = {'soft', 'direct'};
    for j = 1:2
        [~, q] = max(abs(M{j}(:,2)));
        fprintf('%-6s %-7s %14.0f %14.0f %16.0f\n', nm{k}, lab{j}, max(M{j}(:,1)), min(M{j}(:,1)), M{j}(q,2));
    end
end

%% Figure
[~, recName] = fileparts(fSoft);  recName = recName(1:min(15, end));
cS = [37 125 224]/255;  cD = [244 114 48]/255;             % soft blue, direct orange
pale = @(c) 1 - 0.40*(1 - c);
yl = {'Chamber (psi)', 'Speed (rpm)', l3};
if nf > 1, yl{3} = sprintf('%s, %g ms filter', l3, filtMs); end
fig = figure('Name', ['Soft and direct: ' recName], 'Color', 'w', 'Position', [150 40 1250 900]);

% Timing strip: the Pico settings of the soft switch
spanName = {'byp_lead', 'ssv_to_prv', 'prv_dead', 'motor', 'byp_gap', 'dwell'};
span = zeros(6, 2, 2);                                     % setting, start/end, up/down
for k = 1:2
    s = sw(i1(1) + k - 1, :);
    span(:,:,k) = [s(2), min(s(3), s(7)); s(3), s(7); s(7), s(4); ...
                   max(s(3), s(4)), s(5); s(5), s(8); s(8), s(9)] - t0;
end
ms   = round(1000*(span(:,2,:) - span(:,1,:)));            % lengths in ms
show = find(any(ms ~= 0 & ~isnan(ms), 3))';                % settings of 0 ms are left out
nr   = numel(show);
ax = subplot('Position', [0.07, 0.69, 0.90, 0.11]); hold on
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
ylabel('Soft timing');
up = @(f) 0.4 - f*(nr + 0.2);                              % f strip heights above the strip
evName = {'bypass closes', 'SSV on', 'PRV on (both)', 'SSV off'};
[evT, order] = sort(ev(:));  evX = evT;                    % close names are spread out, with a leader line
for e = 2:8, evX(e) = max(evT(e), evX(e-1) + 0.024*diff(xl)); end
for e = 1:8
    plot([evT(e) evX(e)], [0.4 up(0.14)], 'k:', 'LineWidth', 0.8, 'Clipping', 'off');
    text(evX(e), up(0.16), [' ' evName{ceil(order(e)/2)}], 'Rotation', 35, ...
         'FontSize', 9, 'VerticalAlignment', 'bottom');
end
dirName = {'Up: rail A to rail B', 'Down: rail B to rail A'};
for k = 1:2
    text(min(ev(k,:)), up(0.82), dirName{k}, 'FontSize', 10, 'FontWeight', 'bold', ...
         'VerticalAlignment', 'bottom');
end

% Signals: thin single switches first, thick means on top
for q = 1:3
    ax = [ax, subplot('Position', [0.07, 0.49 - (q-1)*0.215, 0.90, 0.17])]; %#ok<AGROW>
    hold on; grid on
    h1 = plot(g, squeeze(soft(:,q,:)), 'Color', pale(cS), 'LineWidth', 0.6);
    h2 = plot(g, squeeze(dirU(:,q,:)), 'Color', pale(cD), 'LineWidth', 0.6);
    plot(g, squeeze(dirD(:,q,:)), 'Color', pale(cD), 'LineWidth', 0.6);
    h3 = plot(g, mS(:,q), 'Color', cS, 'LineWidth', 1.8);
    h4 = plot(g, mU(:,q), 'Color', cD, 'LineWidth', 1.8);
    plot(g, mD(:,q), 'Color', cD, 'LineWidth', 1.8);
    yr = ylim;
    for x = ev(:)', plot([x x], yr, 'k:', 'LineWidth', 0.8); end
    ylim(yr); xlim(xl); ylabel(yl{q});
    if q == 1, hL = [h3(1), h1(1), h4(1), h2(1)]; end
end
xlabel('Time from PRV on of the up switch (s)'); linkaxes(ax, 'x');
lg = legend(hL, {sprintf('Soft, mean of %d', numel(i1)), 'Soft, single switches', ...
                 sprintf('Direct, mean of %d up, %d down', numel(dUp), numel(dDown)), ...
                 'Direct, single switches'}, 'NumColumns', 4);
set(lg, 'FontSize', 8, 'Position', [0.16, 0.945, 0.72, 0.022]);

%% Save
if savePng
    print(fig, fullfile(fileparts(fSoft), [recName '_soft_vs_direct.png']), '-dpng', '-r150');
end
