clc; clear all; close all;

out = sim('comparison_simulation');
logs = out.logsout;

dp = logs.getElement('dp_sweep').Values;
qt = logs.getElement('Q_turbine').Values;
qm = logs.getElement('Q_motor').Values;

% Evaluate the ramp pressure at each flow signal's sample times
dp_t = interp1(dp.Time, dp.Data(:), qt.Time, 'linear');
dp_m = interp1(dp.Time, dp.Data(:), qm.Time, 'linear');

figure;
plot(qt.Data(:)*60000, dp_t/1e6, 'LineWidth', 1.8);
hold on;
plot(qm.Data(:)*60000, dp_m/1e6, '--', 'LineWidth', 1.8);
grid on;
xlabel('Inlet flow (L/min)');
ylabel('Pressure difference, \DeltaP (MPa)');
legend('Turbine', 'Fixed-displacement motor', 'Location', 'best');
title('Pressure difference versus inlet flow at 600 rpm');