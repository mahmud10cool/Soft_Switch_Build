%% plot_cycle.m - overlay every up-and-down pair of a "cycle" recording from capture_run.m
% Each pair (rail A to B, then B to A) has its own colour and legend entry, and is lined up
% where the SSV turns on for the up switch. Other figures: plot_cycle_all.m
% The strip above the pressure shows the Pico timing settings (byp_lead, ssv_to_prv, motor,
% dwell ...), measured from the recorded coil events, so it fits any file.
% "Start time" of a switch = the moment its SSV coil turns ON, in seconds from SYNC.
% Only switches that are inside the recorded data are drawn.

%% Settings
matFile  = '20261223_171924_cycle_a_10.mat';   % asks for a file if this is not found
filtMs   = 25;             % current filter window in ms (0 = raw); pressure and speed stay raw
savePng  = true;           % save the figure next to the .mat file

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
Y  = [S.P.chamber_psi(:), S.P.speed_rpm(:), S.P.current_a(:)];
yl = {'Chamber (psi)', 'Speed (rpm)', 'Current (A)'};
et = S.E.t_s(:);  no = S.E.switch_no(:);  on = logical(S.E.on(:));
coil = cellstr(S.E.coil);  coil = coil(:);

%% Filter the current
% A moving median removes the spikes, then a moving mean smooths what is left. Both windows
% are centred on each sample, so the filtered current is not delayed.
nf = 2*floor(filtMs/1000 / median(diff(t)) / 2) + 1;      % window in samples, always odd
if nf > 1
    raw = Y(:,3);
    Y(:,3) = movmean(movmedian(raw, nf), nf);
    yl{3} = sprintf('Current (A), %g ms filter', filtMs);
    fprintf('Current filter: %d samples, sample-to-sample noise %.3f -> %.4f A\n', ...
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
fig = figure('Name', 'Up and down, all pairs overlaid', 'Color', 'w', 'Position', [150 40 1250 900]);
ev = [sw(i1(1), 2:5); sw(i1(1)+1, 2:5)] - sw(i1(1), 3);    % event times of the first pair
xl = [ev(1,1) - 0.4, ev(2,4) + 0.6];
pairName = cell(numel(i1), 1);
for j = 1:numel(i1)
    pairName{j} = sprintf('#%d up %.2f s, #%d down %.2f s', ...
                          sw(i1(j),1), sw(i1(j),3), sw(i1(j)+1,1), sw(i1(j)+1,3));
end

% Timing strip: one row per Pico setting, drawn for the first pair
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
ax = subplot('Position', [0.07, 0.715, 0.90, 0.115]); hold on
for x = ev(:)', plot([x x], [0.4 nr+0.6], 'k:', 'LineWidth', 0.8); end
for y = 1:nr
    for k = 1:2
        d = ms(show(y),1,k);  if isnan(d) || d == 0, continue, end
        x = sort(span(show(y),:,k));  cut = x(2) > xl(2);  x(2) = min(x(2), xl(2));   % cut: runs off the plot
        plot(x, [y y], '-', 'Color', [0.1 0.1 0.1], 'LineWidth', 1.5);
        for xe = x(1:2-cut), plot([xe xe], y + [-0.25 0.25], '-', 'Color', [0.1 0.1 0.1], 'LineWidth', 1.5); end
        if cut,                         xt = x(1) - 0.004*diff(xl);  al = 'right';
        elseif diff(x) > 0.15*diff(xl), xt = mean(x);                al = 'center';
        else,                           xt = x(2) + 0.004*diff(xl);  al = 'left';
        end
        text(xt, y, sprintf(' %s = %d ms ', spanName{show(y)}, d), 'Interpreter', 'none', ...
             'FontSize', 9, 'HorizontalAlignment', al, 'BackgroundColor', 'w', 'Margin', 1);
    end
end
set(ax, 'YDir', 'reverse', 'YLim', [0.4 nr+0.6], 'XLim', xl, 'YTick', [], 'XTick', [], 'Box', 'on');
ylabel('Pico timing');
up = @(f) 0.4 - f*(nr + 0.2);                              % f strip heights above the strip
for k = 1:2
    for e = 1:4
        text(ev(k,e), up(0.05), [' ' evName{e}], 'Rotation', 35, ...
             'FontSize', 9, 'VerticalAlignment', 'bottom');
    end
end
dirName = {'Up: rail A to rail B', 'Down: rail B to rail A'};
for k = 1:2
    text(ev(k,1), up(0.66), dirName{k}, 'FontSize', 10, 'FontWeight', 'bold', ...
         'VerticalAlignment', 'bottom');
end

% Signals
for q = 1:3
    ax = [ax, subplot('Position', [0.07, 0.515 - (q-1)*0.225, 0.90, 0.18])]; %#ok<AGROW>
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
        lg = legend(h, pairName); set(lg, 'Position', [0.44 0.522 0.21 0.088]);
    end
end
xlabel('Time from SSV on of the up switch (s)'); linkaxes(ax, 'x');

%% Save
if savePng
    [p, n] = fileparts(f);
    print(fig, fullfile(p, [n '_up_down_overlay.png']), '-dpng', '-r150');
end
