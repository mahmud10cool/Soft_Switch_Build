%% plot_two_switches.m - precompression + decompression: pressure, speed, torque, D/(2*pi)*DeltaP
% Chamber run and rail run come from capture_precompress.m (same leads, same time axis).
chamberFile = fullfile("data", "20261229_152454_precomp_a_10_chamber_A495_B1513psi_-541rpm.mat");
railFile    = fullfile("data", "20261229_152559_precomp_a_10_rail_A495_B1513psi_-546rpm.mat");
firstSw  = 3;         % first of the two switches (odd: A->B, then B->A)
D        = 0.8e-6;    % m^3/rev, Takako pump/motor
ssvClose = 72;        % ms, SSV off command -> pump unloaded (seen in the torque of this run)
nSmooth  = 5;         % samples, moving average of speed and D/(2*pi)*DeltaP (1 = none)
tPre     = 100;       % ms shown before the first switch
tPost    = 250;       % ms shown after the second switch's bypass opens

C = load(chamberFile);  R = load(railFile);
P = C.P;  E = C.E;  info = C.info;

% Time in ms, 0 = bypass closes on the first switch
sw = [firstSw, firstSw + 1];
t0 = min(E.t_s(E.switch_no == sw(1)));
t  = 1000 * (P.t_s - t0);
pCh   = P.chamber_psi;
pRail = interp1(R.P.t_s, R.P.rail_psi, P.t_s, "linear", NaN);   % rail run on the chamber run's times

% Command times and pump torque D/(2*pi)*DeltaP of each switch
coil  = string(E.coil);
isSSV = startsWith(coil, "SSV");
isPRV = startsWith(coil, "PRV");
psi2Pa  = 6894.757;
turnSgn = sign(mean(P.speed_rpm, "omitnan"));          % same sign convention as the torque sensor
ev   = zeros(2, 3);                                    % SSV opens, PRV switches, bypass opens
Thyd = zeros(height(P), 1);                            % 0 while the SSV is centred (pump unloaded)
for i = 1:2
    e = E.switch_no == sw(i);
    ev(i,1) = min(E.t_s(e & isSSV & E.on));
    ev(i,2) = min(E.t_s(e & isPRV & E.on));
    ev(i,3) = max(E.t_s(e & ~isSSV & ~isPRV & E.on));
    tOff    = max(E.t_s(e & isSSV & ~E.on));
    toB = any(e & isPRV & E.on & endsWith(coil, "b"));
    up  = toB == (info.rail_b_psi > info.rail_a_psi);  % true: low -> high rail
    dp  = pCh - pRail;                                 % pump outlet - inlet
    if ~up, dp = -dp; end
    k = P.t_s >= ev(i,1) & P.t_s <= tOff + ssvClose / 1000;
    Thyd(k) = turnSgn * D / (2*pi) * dp(k) * psi2Pa;   % N*m
end
ev = 1000 * (ev - t0);
speed = movmean(P.speed_rpm, nSmooth);
Thyd  = movmean(Thyd, nSmooth, "omitnan");

xl = [-tPre, ev(2,3) + tPost];
k  = t >= xl(1) & t <= xl(2);
blue = [0 0 1];  red = [1 0 0];  orange = [0.85 0.33 0.10];
lw = 1.5;

figure("Color", "w", "Position", [100 40 1000 950]);
tl = tiledlayout(4, 1, "TileSpacing", "compact", "Padding", "compact");
title(tl, sprintf("Precompression and decompression (switches %d and %d)", sw), "FontWeight", "bold");
xlabel(tl, "Time (ms)");
ax = gobjects(4, 1);

ax(1) = nexttile;  hold on
plot(t(k), pCh(k),   "Color", blue, "LineWidth", lw, "DisplayName", "Chamber");
plot(t(k), pRail(k), "Color", red,  "LineWidth", lw, "DisplayName", "Rail");
ylabel("Pressure (psi)");  legend("Location", "best");

ax(2) = nexttile;  hold on
plot(t(k), speed(k), "Color", blue, "LineWidth", lw);
ylabel("Speed (rpm)");

ax(3) = nexttile;  hold on
plot(t(k), P.torque_nm(k), "Color", blue, "LineWidth", lw);
ylabel("Torque (Nm)");

ax(4) = nexttile;  hold on
plot(t(k), P.torque_nm(k), "Color", blue, "LineWidth", lw, "DisplayName", "Measured");
plot(t(k), Thyd(k), "Color", orange, "LineWidth", lw, ...
    "DisplayName", sprintf("D\\DeltaP/2\\pi (%.1f cc/rev)", D * 1e6));
ylabel("Torque (Nm)");  legend("Location", "best");

% Valve commands
names = ["SSV opens", "PRV switches", "Bypass opens"];
for j = 1:4
    grid(ax(j), "on");  box(ax(j), "on");
    for i = 1:2
        for m = 1:3
            h = xline(ax(j), ev(i,m), "--", "Color", [0.45 0.45 0.45], "HandleVisibility", "off");
            if j == 1
                h.Label = names(m);  h.FontSize = 8;
                h.LabelVerticalAlignment = "middle";
            end
        end
    end
end
linkaxes(ax, "x");  xlim(ax(1), xl);

% exportgraphics(gcf, "two_switches.png", "Resolution", 300);   % uncomment to save