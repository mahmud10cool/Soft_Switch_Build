%% plot_two_switches.m - two consecutive switches from one capture_precompress run
file    = fullfile("data", "20261229_151818_precomp_a_10_chamber_A495_B1510psi_-528rpm.mat");
firstSw = 3;          % first of the two switches (odd: A->B then B->A)
tPre    = 100;        % ms shown before the first switch
tPost   = 300;        % ms shown after the second switch's bypass opens

D = load(file);  P = D.P;  E = D.E;  info = D.info;

% Time in ms, 0 = bypass closes on the first switch
sw   = [firstSw, firstSw + 1];
t0   = min(E.t_s(E.switch_no == sw(1)));
tEnd = max(E.t_s(E.switch_no == sw(2)));
t    = 1000 * (P.t_s - t0);
xl   = [-tPre, 1000 * (tEnd - t0) + tPost];
k    = t >= xl(1) & t <= xl(2);

% Valve command times of each switch
coil  = string(E.coil);
isSSV = startsWith(coil, "SSV");
isPRV = startsWith(coil, "PRV");
ev = zeros(2, 3);                                      % SSV opens, PRV switches, bypass opens
for i = 1:2
    e = E.switch_no == sw(i);
    ev(i,1) = min(E.t_s(e & isSSV & E.on));
    ev(i,2) = min(E.t_s(e & isPRV & E.on));
    ev(i,3) = max(E.t_s(e & ~isSSV & ~isPRV & E.on));
end
ev = 1000 * (ev - t0);

figure("Color", "w", "Position", [100 60 1000 800]);
tl = tiledlayout(3, 1, "TileSpacing", "compact", "Padding", "compact");
title(tl, sprintf("Precompression and decompression (switches %d and %d)", sw), "FontWeight", "bold");
xlabel(tl, "Time (ms)");

vars   = ["chamber_psi", "speed_rpm", "torque_nm"];
yNames = ["Chamber pressure (psi)", "Speed (rpm)", "Torque (Nm)"];
names  = ["SSV opens", "PRV switches", "Bypass opens"];
cols   = [0 0.6 0; 0.85 0.33 0.1; 0.5 0.5 0.5];
ax = gobjects(3, 1);
for j = 1:3
    ax(j) = nexttile;  hold on;  grid on;  box on
    plot(t(k), P.(vars(j))(k), "b", "LineWidth", 1.5, "HandleVisibility", "off");
    for m = 1:3
        for i = 1:2
            h = xline(ev(i,m), "--", "Color", cols(m,:), "LineWidth", 1.2, "DisplayName", names(m));
            if i == 2, h.HandleVisibility = "off"; end
        end
    end
    ylabel(yNames(j));
end

yline(ax(1), info.rail_a_psi, "k:", sprintf("Rail A = %.0f psi", info.rail_a_psi), "HandleVisibility", "off");
yline(ax(1), info.rail_b_psi, "k:", sprintf("Rail B = %.0f psi", info.rail_b_psi), "HandleVisibility", "off");
legend(ax(1), "Location", "best");
linkaxes(ax, "x");
xlim(ax(1), xl);

% exportgraphics(gcf, "two_switches.png", "Resolution", 300);   % uncomment to save