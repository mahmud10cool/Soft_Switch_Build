%% plot_cycle.m - overlay every up-and-down pair of a "cycle" recording from capture_run.m
% Each pair (rail A to B, then B to A) has its own colour and legend entry, and is lined up
% where the SSV turns on for the up switch. Other figures: plot_cycle_all.m
% The strip above the pressure shows the Pico timing settings (byp_lead, ssv_to_prv, motor,
% dwell ...), measured from the recorded coil events, so it fits any file.
% The plot always covers one up and one down switch, whatever the timing: from the up switch's
% bypass closing until the switch after the down one starts (at most tailMax after SSV off).
% "Start time" of a switch = the moment its SSV coil turns ON, in seconds from SYNC.
% Only switches that are inside the recorded data are drawn, and the first pair is left out
% (skipPairs).

%% Settings
matFile  = '';             % '' = newest cycle recording, or a name like '20261223_011347_cycle_a_10.mat'
filtMs   = 25;             % torque/current filter window in ms (0 = raw); pressure and speed stay raw
skipPairs = 1;             % leave out this many up-and-down pairs at the start (0 = show all)
tailMax  = 0.6;            % longest time shown after the down switch's SSV off, in s
savePng  = true;           % save the figure next to the .mat file

%% Load
folder = fileparts(mfilename('fullpath'));
f = char(matFile);
if isempty(f)
    % Newest cycle recording, by the date and time capture_run.m puts in the file name.
    % Looks in the data folder and next to this script, then in the current folder.
    % Other recordings (rec, switch, direct) are skipped.
    places = {fullfile(folder, 'data'), folder, fullfile(pwd, 'data'), pwd};
    newest = '';
    for k = 1:numel(places)
        d = dir(fullfile(places{k}, '*_cycle_*.mat'));
        for j = 1:numel(d)
            stamp = regexp(d(j).name, '^\d{8}_\d{6}(?=_cycle_)', 'match', 'once');
            if isempty(stamp), continue, end
            both = sort({newest, stamp});
            if ~strcmp(stamp, newest) && strcmp(both{2}, stamp)
                newest = stamp;  f = fullfile(places{k}, d(j).name);
            end
        end
    end
elseif ~exist(f, 'file')
    f = fullfile(folder, 'data', f);
end
if isempty(f) || ~exist(f, 'file')
    [n, p] = uigetfile('*.mat', 'Pick a cycle recording');
    if isequal(n, 0), return, end
    f = fullfile(p, n);
end
[~, recName] = fileparts(f);
fprintf('Plotting %s\n', f);
S = load(f);
t  = S.P.t_s(:);
if any(strcmp(S.P.Properties.VariableNames, 'torque_nm')), c3 = S.P.torque_nm(:); l3 = 'Torque (N m)'; else, c3 = S.P.current_a(:); l3 = 'Current (A)'; end   % torque since 2026-12-27
Y  = [S.P.chamber_psi(:), S.P.speed_rpm(:), c3];
yl = {'Chamber (psi)', 'Speed (rpm)', l3};
et = S.E.t_s(:);  no = S.E.switch_no(:);  on = logical(S.E.on(:));
coil = cellstr(S.E.coil);  coil = coil(:);

%% Filter the third signal (torque, or current in older recordings)
% A moving median removes the spikes, then a moving mean smooths what is left. Both windows
% are centred on each sample, so the filtered signal is not delayed.
nf = 2*floor(filtMs/1000 / median(diff(t)) / 2) + 1;      % window in samples, always odd
if nf > 1
    raw = Y(:,3);
    Y(:,3) = movmean(movmedian(raw, nf), nf);
    yl{3} = sprintf('%s, %g ms filter', l3, filtMs);
    fprintf('%s filter: %d samples, sample-to-sample noise %.3f -> %.4f\n', l3, ...
            nf, std(diff(raw)), std(diff(Y(:,3))));
end

%% Find the switches
isSSV = strncmp(coil, 'SSV', 3);  isPRV = strncmp(coil, 'PRV', 3);
isBYP = strncmp(coil, 'BYP', 3);
% columns: 1 number, 2 bypass closes, 3 SSV on, 4 PRV on, 5 SSV off, 6 one if to rail B,
%          7 old PRV coil off, 8 bypass opens again, 9 next switch starts (NaN if none)
sw = [];
for k = 1:max(no)
    a = et(no == k & isSSV & on);   b = et(no == k & isSSV & ~on);
    r = find(no == k & isPRV & on); c = et(no == k & isBYP);
    if isempty(a) || isempty(b) || isempty(r) || isempty(c), continue, end
    if a(1) >= t(end), continue, end    % happened after the data stops
    o = et(no == k & isPRV & ~on);      if isempty(o), o = et(r(1)); end
    s = et(no == k+1);                  if isempty(s), s = NaN; end
    sw(end+1,:) = [k, min(c), a(1), et(r(1)), b(1), strcmp(coil{r(1)}, 'PRV_b'), ...
                   o(1), max(c), min(s)]; %#ok<SAGROW>
end
nSw = size(sw, 1);
if nSw == 0, error('No complete switch found in %s', f); end
fprintf('%d of %d switches are inside the recorded %.2f s\n', nSw, max(no), t(end));

cols = [ 37 125 224; 244 114  48;   0 184 148; 242 166   0; ...
        238 127 172;   0 138  23; 106  76 226; 236  70  71] / 255;
col = @(k) cols(mod(k-1, 8) + 1, :);
evName  = {'bypass closes', 'SSV on', 'PRV on', 'SSV off'};

%% Plot
i1 = find(sw(1:end-1,6) == 1 & sw(2:end,6) == 0 & diff(sw(:,1)) == 1)';   % rows of the up switches
if isempty(i1), error('No up-and-down pair found in %s', f); end
nSkip = skipPairs;
if nSkip >= numel(i1)
    nSkip = 0;  fprintf('Only %d pair(s) recorded, so none are left out\n', numel(i1));
end
i1 = i1(nSkip+1:end);
fig = figure('Name', ['Up and down pairs: ' recName], 'Color', 'w', 'Position', [150 40 1250 900]);
ev = [sw(i1(1), 2:5); sw(i1(1)+1, 2:5)] - sw(i1(1), 3);    % event times of the first pair shown
xl = [ev(1,1), min(sw(i1(1)+1, 9) - sw(i1(1), 3), ev(2,4) + tailMax)];   % min skips a NaN (no next switch)
xl = xl + [-0.015 0.015]*diff(xl);                         % so the first and last lines are not on the frame
pairName = cell(numel(i1), 1);
for j = 1:numel(i1)
    pairName{j} = sprintf('#%d up %.2f s, #%d down %.2f s', ...
                          sw(i1(j),1), sw(i1(j),3), sw(i1(j)+1,1), sw(i1(j)+1,3));
end

% Timing strip: one row per Pico setting, drawn for the first pair shown
spanName = {'byp_lead', 'ssv_to_prv', 'prv_dead', 'motor', 'byp_gap', 'dwell'};
span = zeros(6, 2, 2);                                     % setting, start/end, up/down
for k = 1:2
    s = sw(i1(1) + k - 1, :);
    span(:,:,k) = [s(2), min(s(3), s(7)); ...              % bypass closed -> first valve moves
                   s(3), s(7); ...                         % SSV shift -> PRV switch (can be < 0)
                   s(7), s(4); ...                         % old PRV coil off -> new one on
                   max(s(3), s(4)), s(5); ...              % both switched -> SSV centre
                   s(5), s(8); ...                         % SSV centre -> bypass open
                   s(8), s(9)] - sw(i1(1), 3);             % bypass open -> next switch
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
ylabel('Pico timing');
up = @(f) 0.4 - f*(nr + 0.2);                              % f strip heights above the strip
% Event names. Where two events are close, the later name is moved right and a slanted
% line leads back to its event.
[evT, order] = sort(ev(:));  evX = evT;
for e = 2:8, evX(e) = max(evT(e), evX(e-1) + 0.024*diff(xl)); end
for e = 1:8
    plot([evT(e) evX(e)], [0.4 up(0.14)], 'k:', 'LineWidth', 0.8, 'Clipping', 'off');
    text(evX(e), up(0.16), [' ' evName{ceil(order(e)/2)}], 'Rotation', 35, ...
         'FontSize', 9, 'VerticalAlignment', 'bottom');
end
dirName = {'Up: rail A to rail B', 'Down: rail B to rail A'};
for k = 1:2
    text(ev(k,1), up(0.82), dirName{k}, 'FontSize', 10, 'FontWeight', 'bold', ...
         'VerticalAlignment', 'bottom');
end

% Signals
for q = 1:3
    ax = [ax, subplot('Position', [0.07, 0.49 - (q-1)*0.215, 0.90, 0.17])]; %#ok<AGROW>
    hold on; grid on
    h = [];
    for j = 1:numel(i1)
        tj = t - sw(i1(j), 3);  m = tj >= xl(1) & tj <= xl(2);
        h = [h, plot(tj(m), Y(m,q), 'Color', col(j + nSkip), 'LineWidth', 0.9)]; %#ok<AGROW>
    end
    yr = ylim;
    for x = ev(:)', plot([x x], yr, 'k:', 'LineWidth', 0.8); end
    ylim(yr); xlim(xl); ylabel(yl{q});
    if q == 1
        hPair = h;
    end
end
xlabel('Time from SSV on of the up switch (s)'); linkaxes(ax, 'x');
nCol = min(5, numel(hPair));                               % legend in rows across the top, off the curves
lg = legend(hPair, pairName, 'NumColumns', nCol);
set(lg, 'FontSize', 8, 'Position', [0.52 - 0.09*nCol, 0.945, 0.18*nCol, 0.022*ceil(numel(hPair)/nCol)]);

%% Save
if savePng
    [p, n] = fileparts(f);
    print(fig, fullfile(p, [n '_up_down_overlay.png']), '-dpng', '-r150');
end
