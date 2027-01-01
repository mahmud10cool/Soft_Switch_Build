%RUN_DIRECT_SWITCH_SIM  Direct switching: Simulink (copy of normal.slx) against the recordings.
%
% Put this file and direct_switch_mean.csv in the folder with normal.slx and param_file_2.m,
% then press Run. normal.slx and param_file_2.m are not changed: the script works on a copy,
% normal_direct_fit.slx, which it makes again on every run.
clear; clc;

%% ------------------------------ Settings ------------------------------
V_total = 150e-6;                       % m^3, chamber plus hoses
% Each row: air content, valve area (mm^2), valve natural frequency (rad/s).
% Area and frequency were fitted to the recordings separately for each air content.
cases = [0.001  0.602  479.5
         0.05   0.979  295.5
         0.065  1.094  275.4];
model = 'normal_direct_fit';
psi   = 6894.757;

%% ------------------------------ Measured curves ------------------------------
m = dlmread('direct_switch_mean.csv', ',', 1, 0);   % mean of 8 up and 10 down switches
tm = m(:,1)*1e3;  up = m(:,2);  dn = m(:,4);        % ms after the PRV command, psi
PL = (mean(up(tm < 80)) + mean(dn(tm > 400)))/2;
PH = (mean(dn(tm < 80)) + mean(up(tm > 400)))/2;
half = (PL + PH)/2;
tUp = tm - tm(find(up > half, 1));                  % time zero = halfway between the rails
tDn = tm - tm(find(dn < half, 1));

%% ------------------------------ Make the copy and run it ------------------------------
run('param_file_2.m');
if bdIsLoaded(model), close_system(model, 0); end
copyfile('normal.slx', [model '.slx'], 'f');
load_system(model);
set_param(model, 'InitFcn', '', 'StopTime', '1.2');  % InitFcn would reload param_file_2.m over our values

param.P_M = PL*psi;  param.P_H = PH*psi;
param.P_initial = param.P_M;
param.V1_0 = V_total - (param.VA_0 + param.VP_0 + param.VT_0);   % the model adds the hoses itself
param.delay_switch = 0.09;                           % s, only shifts the curves in time

nC = size(cases, 1);  S = cell(1, nC);
fprintf('%8s %12s %12s %10s %10s %10s\n', 'air (%)', 'oil up cm3', 'oil dn cm3', 'loss up J', 'loss dn J', 'misfit psi');
for i = 1:nC
    param.air = cases(i,1);  param.max_Avt = cases(i,2)*1e-6;  param.wn = cases(i,3);
    out = sim(model);
    t = out.Px.Time(:);  p = out.Px.Data(:)/psi;
    tq = out.valve_flow.Time(:);       q = out.valve_flow.Data(:);
    tl = out.Throttling_Loss.Time(:);  E = out.Throttling_Loss.Data(:);
    u = t >= 0.2 & t < 0.75;   d = t >= 0.75;        % up command at 0.2 s, down at 0.75 s
    s.tu = (t(u) - t(find(u & p > half, 1)))*1e3;    s.pu = p(u);
    s.td = (t(d) - t(find(d & p < half, 1)))*1e3;    s.pd = p(d);
    S{i} = s;
    a = tq >= 0.2 & tq < 0.75;  b = tq >= 0.75;
    oil = [trapz(tq(a), q(a)) -trapz(tq(b), q(b))]*1e6;
    [~, k] = min(abs(tl - 0.74));
    loss = [E(k) E(end) - E(k)];
    % misfit up to the moment the measured pressure first reaches the new rail (the model has no overshoot)
    [x, k] = unique(s.tu);  ku = tUp > -40 & tUp <= tUp(find(up >= PH - 15, 1));
    e1 = interp1(x, s.pu(k), tUp(ku)) - up(ku);
    [x, k] = unique(s.td);  kd = tDn > -40 & tDn <= tDn(find(dn <= PL + 15, 1));
    e2 = interp1(x, s.pd(k), tDn(kd)) - dn(kd);
    fprintf('%8.1f %12.2f %12.2f %10.2f %10.2f %10.0f\n', 100*cases(i,1), oil, loss, sqrt(mean([e1; e2].^2)));
end
close_system(model, 0);

%% ------------------------------ Plot ------------------------------
fg = figure('Color', 'w', 'Units', 'inches', 'Position', [1 1 7 2.8]);
if exist('theme') > 0, try, theme(fg, 'light'); catch, end, end      %#ok<EXIST>
g = linspace(0.75, 0.15, nC);  names = {'Low to high rail', 'High to low rail'};
for c = 1:2
    ax = subplot(1, 2, c);  hold(ax, 'on');
    if c == 1, plot(ax, tUp, up*psi/1e6, 'Color', [42 120 214]/255, 'LineWidth', 1.5);
    else,      plot(ax, tDn, dn*psi/1e6, 'Color', [42 120 214]/255, 'LineWidth', 1.5); end
    L = {'Measured'};
    for i = 1:nC
        s = S{i};
        if c == 1, plot(ax, s.tu, s.pu*psi/1e6, '--', 'Color', g(i)*[1 1 1], 'LineWidth', 1);
        else,      plot(ax, s.td, s.pd*psi/1e6, '--', 'Color', g(i)*[1 1 1], 'LineWidth', 1); end
        L{end+1} = sprintf('Simulated, %g%% air', 100*cases(i,1));   %#ok<SAGROW>
    end
    xlim(ax, [-30 90]);  ylim(ax, [0 13]);  grid(ax, 'on');  title(ax, names{c});
    xlabel(ax, 'Time from halfway point (ms)');  ylabel(ax, 'Chamber pressure (MPa)');
    set(ax, 'FontName', 'Helvetica', 'FontSize', 8);
    if c == 1, legend(ax, L, 'Location', 'southeast', 'FontSize', 7); else, legend(ax, L, 'Location', 'northeast', 'FontSize', 7); end
end
