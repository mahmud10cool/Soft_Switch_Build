function fig_energy_per_pair
%FIG_ENERGY_PER_PAIR  Energy used by one up-and-down pair of switches, with and without the soft-switch.
%
% The chamber ends every pair as it started, so everything that went in was lost:
%     energy used = energy taken from the rails + energy taken from the shaft
%
%   Shaft   measured: torque times speed, from SSV on to 100 ms after SSV off.
%   Rails   CALCULATED, because flow was not measured. The chamber takes in a volume dV going up
%           and gives it back going down. Only the part that comes from, or goes back to, the OLD
%           rail avoids the pressure difference dP. With x = how far the chamber pressure has come
%           when the PRV lets go of the old rail (read from the data):
%               rails = dP*dV*(1 - x_up - x_down)
%           Direct: x = 0, so dP*dV is lost. Mode 2: x is about 0, so the same is taken, but the
%           shaft gets part of it. Mode 1, ideal: x = 1, so the rails GAIN dP*dV and the shaft pays.
%   dV      from the shaft revolutions, averaged over all switches (setting below).
%
% Not included: electrical energy of the motor (not recorded), friction while the shaft idles
% between switches, and the rail-side line, which every method fills and empties as well.
%
% Stand-alone: put it in NEW BUILD DATA COLLECTION (or in FINAL_DATA_AND_FIGURES) and press Run.
% It saves fig_energy_per_pair.pdf, .eps and .png next to this file.

%% ------------------------------ Settings ------------------------------
pairs     = [2 3];                  % up-and-down pairs used (pair 1 is left out)
volume    = NaN;                    % cm^3 moved in one switch. NaN = average from the shaft revolutions
testVol   = [0.58 0.8 1.05 1.2];    % cm^3, volumes tried in the printed sensitivity table
release   = 0.15;                   % the old rail has let go when the rail side has moved this
                                    % share of dP away from it


speed     = [600 600];              % rpm settings drawn for mode 1 and mode 2
eLim      = [0 12];                 % J
figSize   = [3.5 2.3];              % in, width and height (3.5 = one IEEE column)
fontName  = 'Helvetica';
fontSize  = 8;                      % pt
cDirect   = [0.40 0.40 0.40];       % gray
cMode     = [42 120 214; 235 104 52]/255;       % mode 1 blue, mode 2 orange
cFric     = [168 201 241; 248 192 168]/255;     % the same, lighter: friction
cInk      = [0.15 0.15 0.15];

%% ------------------------------ Read the data ------------------------------
here = fileparts(mfilename('fullpath'));
root = fullfile(here, 'FINAL_DATA_AND_FIGURES');
if ~exist(root, 'dir'), root = here; end
T = [];                             % mode, setting, rpm, shaft J as measured, corrected, from pressure, x, cm^3
for mode = 1:2
    dataDir = fullfile(root, sprintf('MODE_%d', mode), 'data');
    if ~exist(dataDir, 'dir'), error('Put this file in NEW BUILD DATA COLLECTION or in FINAL_DATA_AND_FIGURES.'); end
    d = dir(fullfile(dataDir, '*_parameters.txt'));                 % lists the files of each speed
    if isempty(d), error('No *_parameters.txt in %s', dataDir); end
    n    = sort({d.name});
    txt  = fileread(fullfile(dataDir, n{end}));
    val  = @(name) str2double(regexp(txt, [name '\s+([-\d.]+)'], 'tokens', 'once'));
    rest = val('torque at rest');                                   % N m, removed below
    dP(mode) = (val('rail B') - val('rail A'))*6894.76;             %#ok<AGROW> % Pa
    runs = regexp(txt, '(\d+) rpm  chamber: (\S+)\.mat\s+rail:\s+(\S+)\.mat', 'tokens');
    for i = 1:numel(runs)
        ch = read_switches(fullfile(dataDir, runs{i}{2}), pairs, rest);
        ra = read_switches(fullfile(dataDir, runs{i}{3}), pairs, rest);
        T  = [T; mode str2double(runs{i}{1}) one_pair(ch, ra, release)];    %#ok<AGROW>
    end
end
dP = mean(dP);

% Mode 2 with the motor off: the shaft starts at rest, so count what it holds at its fastest
c = dir(fullfile(dataDir, '*_auto_*_maxonoff_data.csv'));  r = dir(fullfile(dataDir, '*_rail_*_maxonoff_data.csv'));
if isempty(c) || isempty(r), error('Motor-off recordings not found in %s', dataDir); end
ch  = read_switches(fullfile(dataDir, c(end).name(1:end-9)), pairs, NaN);
ra  = read_switches(fullfile(dataDir, r(end).name(1:end-9)), pairs, NaN);
off = one_pair(ch, ra, release);
E = 0;
for q = 1:numel(ch)                                                 % all up and down switches
    k = ch(q).t >= 0;  P = ch(q).tq.*ch(q).rpm*2*pi/60;
    E = E + trapz(ch(q).t(k), max(movmean(P(k), 5), 0))/numel(pairs);
end
off(2) = E;

%% ------------------------------ Energy balance of one pair ------------------------------
if isnan(volume), volume = mean(T(:,8)); end
direct = dP*volume*1e-6;                                            % J, direct switching
rails  = direct*(1 - T(:,7));                                       % J, T(:,7) = x_up + x_down
used   = [rails - T(:,5), rails - T(:,4)];                          % friction corrected, as measured
usedOff = direct*(1 - off(5)) - off(2);

%% ------------------------------ Draw ------------------------------
row = [find(T(:,1) == 1 & T(:,2) == speed(1)), find(T(:,1) == 2 & T(:,2) == speed(2))];
if numel(row) ~= 2, error('That speed was not recorded.'); end
f = figure('Color', 'w', 'WindowStyle', 'normal', 'Units', 'inches', 'Position', [1 1 figSize], ...
    'PaperUnits', 'inches', 'PaperSize', figSize, 'PaperPosition', [0 0 figSize]);
if exist('theme') > 0, try, theme(f, 'light'); catch, end, end      %#ok<EXIST> % ignore dark mode
font = {'FontName', fontName, 'FontSize', fontSize};
h  = figSize(2) - 0.68;  w = figSize(1) - 0.54;
ax = axes('Parent', f, 'Units', 'inches', 'Position', [0.44 0.42 w h]);
hold(ax, 'on');
plot(ax, [0.4 4.6], direct*[1 1], '--', 'Color', cDirect, 'LineWidth', 0.6);
box = @(x, y0, y1, face, edge) patch(x + 0.3*[-1 1 1 -1], [y0 y0 y1 y1], face, 'Parent', ax, 'EdgeColor', edge, 'LineWidth', 0.8);
box(1, 0, direct, cDirect, 'none');
for i = 1:2
    box(i+1, 0, used(row(i),1), cMode(i,:), 'none');
    box(i+1, used(row(i),1) + 0.06, used(row(i),2), cFric(i,:), 'none');    % small gap between the parts
    text(i+1, used(row(i),1)/2, sprintf('%.1f', used(row(i),1)), 'Parent', ax, font{:}, 'Color', 'w', 'HorizontalAlignment', 'center');
end
box(4, 0, usedOff, [1 1 1], cMode(2,:));                            % friction not separated
top = [direct used(row,2)' usedOff];
for i = 1:4
    text(i, top(i) + 0.55, sprintf('%.1f', top(i)), 'Parent', ax, font{:}, 'Color', cInk, 'HorizontalAlignment', 'center');
end
names = {'Direct', '', ''; 'Mode 1', '%d rpm', ''; 'Mode 2', '%d rpm', ''; 'Mode 2', 'motor off', ''};
for i = 1:4
    t2 = names{i,2};  if i == 2 || i == 3, t2 = sprintf(t2, speed(i-1)); end
    text((i - 0.4)/4.2*w, -0.13, names{i,1}, 'Parent', ax, 'Units', 'inches', font{:}, 'Color', cInk, 'HorizontalAlignment', 'center');
    text((i - 0.4)/4.2*w, -0.27, t2, 'Parent', ax, 'Units', 'inches', font{:}, 'Color', cInk, 'HorizontalAlignment', 'center');
end
set(ax, font{:}, 'Box', 'off', 'TickDir', 'out', 'LineWidth', 0.5, 'TickLength', [0.01 0.01], ...
    'XColor', cInk, 'YColor', cInk, 'YGrid', 'on', 'GridColor', [0.8 0.8 0.8], 'GridAlpha', 0.6, ...
    'XLim', [0.4 4.6], 'YLim', eLim, 'XTick', [], 'YTick', eLim(1):2:eLim(2));
ylabel(ax, 'Energy used (J/pair)', font{:}, 'Units', 'inches', 'Position', [-0.30 h/2 0]);

a = axes('Parent', f, 'Units', 'inches', 'Position', [0 figSize(2)-0.20 figSize(1) 0.18]);     % legend
hold(a, 'on');
key = @(x, face) patch(x + [0 0.1 0.1 0], [-0.5 -0.5 0.5 0.5], face, 'Parent', a, 'EdgeColor', 'none');
key(0.50, cMode(1,:));  key(0.61, cMode(2,:));  key(2.05, cFric(1,:));  key(2.16, cFric(2,:));
text(0.76, 0, 'Friction removed', 'Parent', a, font{:}, 'Color', cInk);
text(2.31, 0, 'Friction', 'Parent', a, font{:}, 'Color', cInk);
set(a, 'XLim', [0 figSize(1)], 'YLim', [-1 1], 'Visible', 'off');

%% ------------------------------ Save ------------------------------
out = fullfile(here, 'fig_energy_per_pair');
vec = {'-vector'};  if exist('OCTAVE_VERSION', 'builtin'), vec = {}; end   % needs R2021b or newer
print(f, [out '.pdf'], '-dpdf', vec{:});
print(f, [out '.eps'], '-depsc', '-loose', vec{:});
print(f, [out '.png'], '-dpng', '-r300');

%% ------------------------------ Numbers, all in J per up-and-down pair ------------------------------
% shaft > 0: the oil gave energy to the shaft.  corrected: friction added back.
% from pressure: a check on the correction, from the pressure difference and the pump displacement
fprintf('Oil moved per switch: %.2f cm^3.  Direct switching uses %.1f J per pair (calculated).\n\n', volume, direct);
fprintf('                 ------- shaft, J --------   old rail      rails   -- energy used, J --\n');
fprintf('mode setting  rpm  measured corrected pressure  x_up+x_down   J     corrected  measured\n');
fprintf('%4d %6d %5.0f %8.1f %9.1f %8.1f %10.2f %9.1f %9.1f %9.1f\n', [T(:,1:7) rails used]');
fprintf('   2    off     0 %8.1f         - %8.1f %10.2f %9.1f         - %9.1f  (shaft energy at top speed)\n', ...
    off(2), off(4), off(5), direct*(1 - off(5)), usedOff);
fprintf('\nIf the oil volume were different (energy used, J per pair: corrected / as measured)\n');
fprintf('%8s %8s %18s %18s %14s\n', 'cm^3', 'direct', 'mode 1, slowest', 'mode 2, slowest', 'motor off');
i1 = find(T(:,1) == 1, 1);  i2 = find(T(:,1) == 2, 1);
for v = testVol
    e = dP*v*1e-6;
    fprintf('%8.2f %8.1f %9.1f / %5.1f %9.1f / %5.1f %14.1f\n', v, e, e*(1-T(i1,7)) - T(i1,[5 4]), ...
        e*(1-T(i2,7)) - T(i2,[5 4]), e*(1-off(5)) - off(2));
end

% Does mode 1 remove the throttling of the chamber? This uses pressure only, not the oil volume.
% The loss of a sudden pressure step grows with its square, so a step of 20 % costs 4 %.
fprintf('\nMode 1, pressure still to go when the new rail connects, and the largest pressure error after that\n');
fprintf('setting        to go   error after   loss of that error (direct switching = 100 %%)\n');
dataDir = fullfile(root, 'MODE_1', 'data');
d = dir(fullfile(dataDir, '*_parameters.txt'));  n = sort({d.name});
runs = regexp(fileread(fullfile(dataDir, n{end})), '(\d+) rpm  chamber: (\S+)\.mat\s+rail:\s+(\S+)\.mat', 'tokens');
way = {'up', 'down'};
for i = 1:numel(runs)
    ch = read_switches(fullfile(dataDir, runs{i}{2}), pairs, 0);
    ra = read_switches(fullfile(dataDir, runs{i}{3}), pairs, 0);
    for c = 1:2
        g = zeros(numel(pairs), 2);
        for q = 1:numel(pairs)
            x  = progress(ch(q,c));  y = progress(ra(q,c));  tr = ra(q,c).t;  tc = ch(q,c).t;
            tn = tr(find(y > 0.5 & tr > 0.03, 1));                  % the new rail connects
            g(q,:) = [1 - interp1(tc, x, tn), max(abs(x(tc > tn & tc < ch(q,c).tOff + 0.2) - 1))];
        end
        fprintf('%5s %-5s %8.0f %% %9.0f %% %12.1f %%\n', runs{i}{1}, way{c}, mean(g,1)*100, mean(g(:,2).^2)*100);
    end
end
end

% ==========================================================================
function R = one_pair(ch, ra, release)
% R = [rpm before, shaft J as measured, corrected, from pressure, x_up + x_down, cm^3 per switch]
% Energies and x are summed over one up and one down switch, and averaged over the pairs.
R = zeros(1, 6);  n = size(ch, 1);
for q = 1:n
    for c = 1:2
        a = numbers(ch(q,c), ch(q,c));  b = numbers(ra(q,c), ch(q,c));      % speed and torque repeat
        m = (a + b)/2;
        x = progress(ch(q,c));  y = progress(ra(q,c));
        tc = ch(q,c).t;  tr = ra(q,c).t;
        i  = find(abs(y) > release & tr > 0.03, 1);                         % the old rail lets go
        xr = min(max(interp1(tc, x, tr(i)), 0), 1);
        % Pressure difference across the pump times its flow, while the SSV passes oil (the valve
        % answers about 55 ms after each command)
        pr = interp1(tr, movmean(ra(q,c).p, 3), tc, 'linear', 'extrap');
        dp = (pr - movmean(ch(q,c).p, 3))*6894.76*(3 - 2*c);                % sign: up +, down -
        k  = tc > 0.04 & tc < ch(q,c).tOff + 0.06;
        Ep = trapz(tc(k), dp(k)*0.8e-6.*ch(q,c).rpm(k)/60);
        R  = R + [m(1)/2, m(3), m(4), Ep, xr, a(5)/2]/n;
    end
end
end

function x = progress(s)
% 0 = old rail, 1 = new rail
p0 = mean(s.p(s.t < 0));  p1 = mean(s.p(s.t >= s.tOff + 0.200 & s.t <= s.tOff + 0.450));
x  = (movmean(s.p, 5) - p0)/(p1 - p0);
end

function sw = read_switches(file, pairs, rest)
% Cut one recording into switches, each with t = 0 at its SSV-on command.
% rest = torque reading at rest (N m); NaN: use the reading just before each switch (motor off).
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
        r0 = rest;  if isnan(rest), r0 = mean(M(k & M(:,1) < t0, 4)); end
        s.tq   = M(k,4) - r0;                                       % > 0: the oil drives the shaft
        s.tOff = tE(find(nr == n & ssv & ~on & tE > t0, 1)) - t0;
        sw(i,c) = s;                                                %#ok<AGROW>
    end
end
end

function R = numbers(s, sc)
% R = [speed before (rpm), 10-90 % time (ms), energy as measured (J), corrected (J), oil volume (cm^3)]
% s = the switch, sc = the same switch of the chamber run (gives the progress of the pressure).
% FRICTION: the torque that keeps the shaft turning with no pressure difference, measured in the
% 90 ms before the switch and 200 to 450 ms after the SSV-off command. In between it follows the
% chamber pressure.
before = @(t) t >= -0.090 & t < 0;
after  = @(t) t >= s.tOff + 0.200 & t <= s.tOff + 0.450;
p  = movmean(sc.p, 5);
p0 = mean(sc.p(sc.t < 0));
p1 = mean(sc.p(sc.t >= sc.tOff + 0.200 & sc.t <= sc.tOff + 0.450));
x  = (p - p0)/(p1 - p0);                                            % 0 = old rail, 1 = new rail
i1 = find(x > 0.1 & sc.t > 0, 1);  i9 = find(x > 0.9 & sc.t > 0, 1);
f0 = mean(s.tq(before(s.t)));  f1 = mean(s.tq(after(s.t)));
fric = f0 + (f1 - f0)*min(max(interp1(sc.t, x, s.t, 'linear', 'extrap'), 0), 1);
k  = s.t >= 0 & s.t <= s.tOff + 0.100;                              % counted until 100 ms after SSV off
om = s.rpm*2*pi/60;
m  = s.t >= sc.t(i1) & s.t <= sc.t(i9);
dV = 0.8*trapz(s.t(m), s.rpm(m)/60)/0.8;                            % cm^3: 0.8 cm^3/rev, scaled from 80 to 100 %
R  = [mean(s.rpm(before(s.t))), (sc.t(i9) - sc.t(i1))*1000, ...
      trapz(s.t(k), s.tq(k).*om(k)), trapz(s.t(k), (s.tq(k) - fric(k)).*om(k)), dV];
end
