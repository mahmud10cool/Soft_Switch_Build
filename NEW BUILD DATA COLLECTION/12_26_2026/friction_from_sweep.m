function out = friction_from_sweep(f)
%FRICTION_FROM_SWEEP  Pump friction map from a capture_sweep.m recording.
%   friction_from_sweep          newest data/*_sweep.mat
%   friction_from_sweep(file)    that file
%
% Uses the UP switches. Once the PRV has opened, one pump port is at rail B and the
% other at the chamber, and the Maxon holds the speed nearly constant, so
%     friction torque = D*dp/(2*pi) - torque measured at the Futek
% with dp = rail B - chamber. Everything on the pump side of the torque sensor counts as
% friction; the Maxon's own losses do not. The chamber fills during the switch, so
% each speed covers a range of dp, starting at the full rail difference.
%
% Corrections, all measured from the recording itself:
%   torque and speed zero   Maxon-off run, shaft still, before the SSV shifts
%   SSV coil shift          pressure and speed readings step down while the SSV coil is on
%                           (seen in the Maxon-off run at SSV on). Added back.
%   rail B                  chamber reading before the next (down) switch, when the bypass
%                           joins chamber and rail. Taken per switch: it differs between runs.
%   clipped chamber         below the shift the reading is stuck at 0. The chamber starts at
%                           rail A and its rise only gets steeper, so it lies between rail A
%                           and a straight line to where the reading comes back. The middle
%                           is used, and half that gap goes into the error bar.
% A speed whose rail B reading is more than railTol away from the other speeds is marked
% "check": drawn as an open circle and left out of the line, the surface and the fit.
%
% Saves <name>_friction.png, _friction_full_dp.csv and _friction_map.csv next to the data.

%% Settings
D         = 0.8e-6;     % m3/rev, Takako displacement (nominal)
skipPairs = 1;          % leave out this many up-and-down pairs at each speed
tPrvOpen  = 0.15;       % s after SSV on: the shaft torque jumps, so oil starts to flow
tStart    = 0.26;       % s after SSV on: the torque ringing is mostly gone
tFull     = 0.10;       % s averaged for the full-dp point (shorter if the chamber fills sooner)
filtMs    = 15;         % ms, smoothing of torque, pressure and speed
binPsi    = 50;         % psi, width of the dp bins in the map
railTol   = 0.05;       % allowed difference of a run's rail B from the median of all runs
clipPsi   = 5;          % psi, a chamber reading below this counts as clipped

%% Load
folder = fileparts(mfilename('fullpath'));
if nargin < 1 || isempty(f)
    d = [dir(fullfile(folder, 'data', '*_sweep.mat')); dir(fullfile(folder, '*_sweep.mat'))];
    if isempty(d), error('No *_sweep.mat found in %s', fullfile(folder, 'data')); end
    [~, i] = max([d.datenum]);
    f = fullfile(d(i).folder, d(i).name);
end
f = char(f);
S = load(f); R = S.R;
[outDir, name] = fileparts(f);
k2t = 6894.757 * D / (2*pi);                       % N m per psi

%% Zeros and SSV coil shift, from the Maxon-off run
nS = numel(R); spd = zeros(1, nS);
for k = 1:nS
    c = char(R(k).speed);
    if ~strcmp(c, 'off'), spd(k) = abs(str2double(c)); end
end
k0 = find(spd == 0, 1);
if isempty(k0), error('The recording needs an "off" run: it gives the zeros.'); end
W = switches(R(k0), skipPairs);
P = R(k0).P; b = zeros(0, 2); a = b; tq0 = [];
for w = W
    b(end+1,:) = avg(P, [P.chamber_psi P.speed_rpm], w.tOn + [-0.040 0]);    %#ok<AGROW>
    a(end+1,:) = avg(P, [P.chamber_psi P.speed_rpm], w.tOn + [0.010 0.045]); %#ok<AGROW>
    tq0(end+1) = avg(P, P.torque_nm, w.tOn + [-0.040 0]);                    %#ok<AGROW>
end
dn = ~[W.up];                                      % chamber well above 0 only before down switches
torque0 = mean(tq0);
shiftPsi = mean(b(dn,1) - a(dn,1));
speed0 = mean(b(:,2)); speed0on = mean(a(:,2));    % reading of a still shaft, SSV coil off / on
fprintf('Torque zero %.3f N m | speed zero %.0f rpm (%.0f with the SSV on) | SSV shift %.0f psi\n', ...
        torque0, speed0, speed0on, shiftPsi);

%% Up switches at every speed
ks = find(spd > 0); [~, o] = sort(spd(ks)); ks = ks(o);
F = zeros(0, 10);           % full dp: set, rpm, dp, measured, ideal, friction, error, rail, n, check
C = zeros(0, 5);            % SSV centred: set, friction before up, sd, friction before down, sd
B = zeros(0, 6);            % map: set, rpm, dp, friction, n switches, dp bin
for k = ks
    P = R(k).P; t = P.t_s;
    nf = 2*floor(filtMs/1000 / median(diff(t)) / 2) + 1;
    tq = smooth_(P.torque_nm, nf) - torque0;
    pr = smooth_(P.chamber_psi, nf);
    sp = smooth_(P.speed_rpm, nf);
    W = switches(R(k), skipPairs);
    full = zeros(0, 7); pts = zeros(0, 4); cen = nan(numel(W), 2);
    for i = 1:numel(W)
        w = W(i);
        cen(i, 2 - w.up) = -avg(P, tq, w.tOn + [-0.10 -0.055]);   % SSV centred, ports joined
        if ~w.up, continue, end
        tEnd = w.tNext;                            % bypass still open just before this
        rail = avg(P, P.chamber_psi, tEnd + [-0.10 -0.01]);
        m = t >= w.tOn + tStart & t <= w.tOff;
        i1 = find(t > w.tOn + tPrvOpen & pr >= clipPsi, 1);          % reading comes back
        tBack = min([t(i1); w.tOff]);
        railA = max(0, avg(P, P.chamber_psi, w.tOn + [-0.04 0]));
        top = railA + (shiftPsi + clipPsi - railA) * (t - w.tOn - tPrvOpen) / (tBack - w.tOn - tPrvOpen);
        clipped = t < tBack;
        ch = pr + shiftPsi; ch(clipped) = (railA + top(clipped)) / 2;
        dp = rail - ch;
        rpm = abs(sp - speed0on);
        fr = dp*k2t - tq;
        mf = m & t <= w.tOn + tStart + tFull & clipped;
        full(end+1,:) = [mean(rpm(mf)) mean(dp(mf)) mean(tq(mf)) mean(fr(mf)) rail sum(mf) mean(top(mf) - railA)/2]; %#ok<AGROW>
        mb = m & ~clipped;
        pts = [pts; rpm(mb) dp(mb) fr(mb) i*ones(sum(mb),1)]; %#ok<AGROW>
    end
    n = size(full, 1);
    if n == 0, continue, end
    v = mean(full, 1);
    eP = k2t * v(7);                               % chamber unknown while clipped
    eR = k2t * max(std(full(:,5)), 5);             % rail, switch to switch
    e = sqrt(eP^2 + eR^2 + std(tq0)^2 + std(full(:,4))^2/n);
    F(end+1,:) = [spd(k) v(1) v(2) v(3) v(2)*k2t v(4) e v(5) n 0]; %#ok<AGROW>
    up = cen(~isnan(cen(:,1)), 1); dw = cen(~isnan(cen(:,2)), 2);
    C(end+1,:) = [spd(k) mean(up) std(up) mean(dw) std(dw)]; %#ok<AGROW>
    for q = binPsi*(1:20)
        j = abs(pts(:,2) - q) <= binPsi/2;
        nw = numel(unique(pts(j,4)));
        if nw < 2 || sum(j) < 10, continue, end
        B(end+1,:) = [spd(k) mean(pts(j,1)) mean(pts(j,2)) mean(pts(j,3)) nw q]; %#ok<AGROW>
    end
end

%% Runs whose rail B reading does not agree with the others
medRail = median(F(:,8));
F(:,10) = abs(F(:,8) - medRail) > railTol * medRail;
bad = F(:,10) > 0;
good = ~ismember(B(:,1), F(bad,1));

%% Fit over speed and dp
X = [B(good,2:3); F(~bad,2:3)]; y = [B(good,4); F(~bad,6)];
A = [ones(size(y)) X(:,1)/1000 X(:,2)/100];
c = A \ y; res = sqrt(mean((A*c - y).^2));

%% Report
fprintf('\nFull pressure difference (chamber still near 0 psi):\n');
fprintf('%8s %8s %8s %10s %10s %10s %8s\n', 'set rpm', 'rpm', 'dp psi', 'ideal N m', 'meas. N m', 'friction', '+/-');
fprintf('%8.0f %8.0f %8.0f %10.3f %10.3f %10.3f %8.3f\n', F(:, [1 2 3 5 4 6 7])');
for i = find(bad)'
    fprintf(['CHECK %d rpm: rail B reads %.0f psi here, %.0f psi at the other speeds. With %.0f psi its ' ...
             'friction would be %.3f N m.\n'], F(i,1), F(i,8), medRail, medRail, F(i,6) + k2t*(medRail - F(i,8)));
end
fprintf('\nFit: friction (N m) = %.3f + %.3f*(rpm/1000) + %.4f*(dp psi/100), rms error %.3f N m\n', c, res);
save_csv(fullfile(outDir, [name '_friction_full_dp.csv']), ...
    'set_rpm,rpm,dp_psi,measured_nm,ideal_nm,friction_nm,error_nm,rail_b_psi,n_switches,check', F);
save_csv(fullfile(outDir, [name '_friction_map.csv']), 'set_rpm,rpm,dp_psi,friction_nm,n_switches,dp_bin_psi', B);
out = struct('full', F, 'map', B, 'centred', C, 'fit', c, 'fitRms', res);

%% Plot
ink = [0.04 0.04 0.04]; muted = [0.32 0.32 0.31];
blue = [0.165 0.471 0.839]; aqua = [0.106 0.686 0.478]; gold = [0.929 0.631 0];
fig = figure('Name', ['Pump friction: ' name], 'Color', 'w', 'Position', [80 80 1350 580]);

ax = axes('Parent', fig, 'Position', [0.065 0.13 0.38 0.74]); hold(ax, 'on'); grid(ax, 'on');
if any(bad)
    hb = errorbar(ax, F(bad,2), F(bad,6), F(bad,7), 'o');
    set(hb, 'Color', blue, 'LineWidth', 1.2, 'MarkerFaceColor', 'w', 'MarkerSize', 7);
end
h1 = errorbar(ax, F(~bad,2), F(~bad,6), F(~bad,7), 'o-');
set(h1, 'Color', blue, 'LineWidth', 1.8, 'MarkerFaceColor', blue, 'MarkerSize', 7);
h2 = plot(ax, C(:,1), C(:,4), 's--', 'Color', aqua, 'LineWidth', 1.3, 'MarkerFaceColor', aqua, 'MarkerSize', 6);
h3 = plot(ax, C(:,1), C(:,2), '^--', 'Color', gold, 'LineWidth', 1.3, 'MarkerFaceColor', gold, 'MarkerSize', 6);
xlim(ax, [200 1100]); yl = max([F(:,6)+F(:,7); C(:,4)]); ylim(ax, [0 1.45*yl]);
xlabel(ax, 'Shaft speed (rpm)'); ylabel(ax, 'Friction torque (N m)');
title(ax, sprintf('At the full pressure difference (%.0f to %.0f psi)', min(F(~bad,3)), max(F(~bad,3))), ...
      'FontWeight', 'normal', 'Color', ink);
hh = [h1 h2 h3]; txt = {'Full pressure difference, up switch', ...
    'No difference: SSV centred, chamber at rail B', ...
    'No difference: SSV centred, chamber at rail A'};
if any(bad), hh(end+1) = hb(1); txt{end+1} = 'Same as the line, but its rail B reading is off'; end
legend(hh, txt, 'Location', 'northwest');

a3 = axes('Parent', fig, 'Position', [0.55 0.15 0.34 0.70]); hold(a3, 'on'); grid(a3, 'on');
Bg = B(good,:); sset = unique(Bg(:,1)); q = unique(Bg(:,6));
[Xs, Ys] = meshgrid(sset, q); Z = nan(size(Xs));
for i = 1:numel(Xs)
    j = Bg(:,1) == Xs(i) & Bg(:,6) == Ys(i);
    if any(j), Xs(i) = Bg(j,2); Ys(i) = Bg(j,3); Z(i) = Bg(j,4); end
end
% surf(a3, Xs, Ys, Z, 'FaceColor', 'interp', 'EdgeColor', [1 1 1], 'FaceAlpha', 0.85);
% plot3(a3, Bg(:,2), Bg(:,3), Bg(:,4), 'o', 'MarkerSize', 4, 'MarkerFaceColor', ink, 'MarkerEdgeColor', 'w');
% plot3(a3, F(~bad,2), F(~bad,3), F(~bad,6), 'o-', 'Color', blue, 'LineWidth', 1.8, 'MarkerFaceColor', blue, 'MarkerSize', 6);
% lo = [0.80 0.89 0.98]; hi = [0.05 0.21 0.44];
% colormap(a3, lo + (hi - lo) .* linspace(0, 1, 128)');
% set(a3, 'CLim', [min(B(:,4)) max(B(:,4))]);
% zlim(a3, [0 1.25*max([B(:,4); F(:,6)])]); view(a3, [-37.5 28]);
% xlabel(a3, 'Speed (rpm)'); ylabel(a3, 'Pressure difference (psi)'); zlabel(a3, 'Friction torque (N m)');
% title(a3, 'As the chamber fills (blue line: full pressure difference)', 'FontWeight', 'normal', 'Color', ink);
% cb = colorbar(a3); set(cb, 'Position', [0.93 0.22 0.013 0.52]); ylabel(cb, 'Friction torque (N m)');
% for h = [ax a3], set(h, 'XColor', muted, 'YColor', muted, 'ZColor', muted); end
% 
% png = fullfile(outDir, [name '_friction.png']);
% if exist('exportgraphics', 'file'), exportgraphics(fig, png, 'Resolution', 150);
% else, print(fig, png, '-dpng', '-r110'); end
% fprintf('Saved %s_friction.png and two .csv files in %s\n', name, outDir);
% if nargout == 0, clear out, end
end

%% ------------------------------------------------------------------ helpers
% Complete switches of one run: SSV on/off times, direction, start of the next switch.
function W = switches(r, skipPairs)
E = r.E; coil = cellstr(E.coil); on = logical(E.on(:)); sw = E.switch_no(:);
ssv = strncmp(coil(:), 'SSV', 3); prv = strncmp(coil(:), 'PRV', 3);
W = struct('up', {}, 'tOn', {}, 'tOff', {}, 'tNext', {});
nMax = max(sw);
for n = 2*skipPairs + 1:nMax
    i1 = find(sw == n & ssv & on, 1); i2 = find(sw == n & ssv & ~on, 1); i3 = find(sw == n & prv & on, 1);
    if isempty(i1) || isempty(i2) || isempty(i3), continue, end
    i4 = find(sw == n + 1, 1);                     % first coil change of the next switch
    if isempty(i4), i4 = find(sw == 0 & ~on, 1, 'last'); end
    if isempty(i4), continue, end
    W(end+1) = struct('up', strcmp(coil{i3}, 'PRV_b'), 'tOn', E.t_s(i1), ...
                      'tOff', E.t_s(i2), 'tNext', E.t_s(i4)); %#ok<AGROW>
end
end

function m = avg(P, y, lim)
j = P.t_s >= lim(1) & P.t_s <= lim(2);
m = mean(y(j, :), 1);
end

function y = smooth_(x, n)                         % median then mean, centred (no delay)
if n < 3, y = x; else, y = movmean(movmedian(x, n), n); end
end

function save_csv(file, head, M)
fid = fopen(file, 'w');
fprintf(fid, '%s\n', head);
for i = 1:size(M, 1), fprintf(fid, '%s\n', strjoin(arrayfun(@(v) sprintf('%.5g', v), M(i,:), 'UniformOutput', false), ',')); end
fclose(fid);
end
