%% turbine_free_rotor.m
% Free-spinning reaction turbine driven only by the pressure difference.
% No speed is imposed: the rotor starts from rest and its speed comes from
%     J*domega/dt = T_turbine(dP, omega) - T_drag(omega)
% coupled to the chamber   dPx/dt = beta/V * Q(dP, omega).
% Turbine Q and T are the same Eq. 14 / Eq. 15 as the Hyd_Motor block in
% simulation_turbine.slx. Standalone: does not open or change any model.
% The run stops when the chamber reaches the rail pressure (ideal disengage).

clc; clear; close all;

%% Parameters
p.rho  = 870;  p.beta = 1.8e9;  p.nu = 0.04/870;
p.P_M  = 3.447e6;  p.P_H = 10.342e6;  p.V = 150e-6;
p.r    = 6e-3;            % param.turb_r
p.Ain  = pi*(2e-3)^2;     % param.turb_Ain
p.Aout = 0.10e-6;         % param.turb_Aout
p.sr   = 0.2;             % gap/radius for the drag estimate (ESTIMATE)

E_av = 0.5*p.V/p.beta*(p.P_H - p.P_M)^2;      % ~1.98 J

J_list = [3e-4 1e-6 1e-8 1e-10];   % 3e-4 = paper's J_hyd; 1e-10 ~ bare 2-4 mm rotor
cols   = lines(numel(J_list));

%% Time histories (no drag, then with drag)
figure('Position',[50 50 1150 750]);
for drag = 0:1
    for k = 1:numel(J_list)
        p.J = J_list(k); p.drag = drag;
        [t, y] = run_case(p);
        lbl = sprintf('J = %.0e', p.J);
        ls = '-'; if drag, ls = '--'; end
        subplot(2,3,1); plot(t*1e3, y(:,1)/1e6, ls, 'Color', cols(k,:), 'LineWidth', 1.6, 'DisplayName', [lbl, ' drag=' num2str(drag)]); hold on
        subplot(2,3,2); semilogy(t*1e3, max(y(:,2),1e-3)*30/pi, ls, 'Color', cols(k,:), 'LineWidth', 1.6); hold on
        subplot(2,3,3); plot(t*1e3, 0.5*p.J*y(:,2).^2, ls, 'Color', cols(k,:), 'LineWidth', 1.6); hold on
    end
end
subplot(2,3,1); grid on; xlabel('Time (ms)'); ylabel('Chamber pressure (MPa)'); legend('Location','northwest','FontSize',7)
subplot(2,3,2); grid on; xlabel('Time (ms)'); ylabel('Shaft speed (rpm)')
subplot(2,3,3); grid on; xlabel('Time (ms)'); ylabel('Shaft kinetic energy (J)'); yline(E_av,'k','Available / ideal PD')

%% Sweep J: captured kinetic energy at the end of the transition
Js = logspace(-10, -3, 29);
for drag = 0:1
    KE = zeros(size(Js)); tt = KE; rpm = KE;
    for k = 1:numel(Js)
        p.J = Js(k); p.drag = drag;
        [t, y] = run_case(p);
        KE(k) = 0.5*p.J*y(end,2)^2; tt(k) = t(end); rpm(k) = y(end,2)*30/pi;
    end
    ls = '-'; if drag, ls = '--'; end
    subplot(2,3,4); semilogx(Js, 100*KE/E_av, ls, 'LineWidth', 2); hold on
    subplot(2,3,5); loglog(Js, rpm, ls, 'LineWidth', 2); hold on
    subplot(2,3,6); semilogx(Js, tt*1e3, ls, 'LineWidth', 2); hold on
end
subplot(2,3,4); grid on; xlabel('Rotor inertia J (kg m^2)'); ylabel('Energy captured (% of 1.98 J)');
xline(3e-4,':','paper J'); legend('no drag','with drag est.','Location','northeast')
subplot(2,3,5); grid on; xlabel('Rotor inertia J (kg m^2)'); ylabel('Final speed (rpm)'); xline(3e-4,':')
subplot(2,3,6); grid on; xlabel('Rotor inertia J (kg m^2)'); ylabel('Transition time (ms)'); xline(3e-4,':')
sgtitle('Free reaction turbine (starts at rest), 150 cm^3, 3.45 \rightarrow 10.34 MPa');
saveas(gcf, 'turbine_free_rotor.png');

%% Stall torque comparison (why it barely moves at the paper's inertia)
dP = p.P_H - p.P_M;
fprintf('Stall torque, turbine (2 r Aout dP): %.4f N m\n', 2*p.r*p.Aout*dP);
fprintf('Torque, 0.8 cc/rev PD (D dP / 2pi): %.4f N m\n', 0.8e-6*dP/(2*pi));

%% ---------------------------------------------------------------------
function [t, y] = run_case(p)
opts = odeset('Events', @(t,y) reach_rail(t,y,p), 'RelTol',1e-8, 'AbsTol',[1 1e-6], 'MaxStep',1e-4);
[t, y] = ode15s(@(t,y) rhs(t,y,p), [0 1], [p.P_M; 0], opts);
end

function dy = rhs(~, y, p)
Px = y(1); w = y(2); dp = p.P_H - Px;
den = 1/p.Aout^2 - 1/p.Ain^2;
q = sqrt(max(2*dp/p.rho + (p.r*w)^2, 0)/den);          % Eq. 14
T = p.rho*p.r*q*(q/p.Aout - p.r*w);                     % Eq. 15
Td = 0;
if p.drag && w > 0                                      % disk drag ESTIMATE
    Re = w*p.r^2/p.nu;
    CM = max(2*pi/(p.sr*Re), 3.7*p.sr^0.1*Re^-0.5);
    Td = 2*0.5*CM*p.rho*w^2*p.r^5;
end
dy = [p.beta/p.V*q; (T - Td)/p.J];
end

function [val, term, dir] = reach_rail(~, y, p)
val = p.P_H - y(1); term = 1; dir = -1;
end
