function fig_oil_volume
%FIG_OIL_VOLUME  Oil volume per switch, measured with the pump in mode 1.
%
% In mode 1 the pump fills (or empties) the chamber while the old rail is connected, so the
% oil moved is displacement x shaft turns. This script plots oil moved per MPa against
% chamber pressure, next to what 150 cm^3 of oil with different air contents should give.
%
% It uses the final mode 1 sweep and, for more points, the mode 1 sweeps of 12_31_2026 recorded
% from 01:50 on. Stand-alone: put it in NEW BUILD DATA COLLECTION and press Run.

%% ------------------------------ Settings ------------------------------
pairs   = [2 3];                    % up-and-down pairs used (pair 1 is left out)
D       = 0.8;                      % cm^3/rev
V       = 150;                      % cm^3, chamber plus hoses
beta    = 1.8e9;                    % Pa
airs    = [0.001 0.05 0.065];        % air contents drawn
rails   = [500 1500]*6894.757;      % Pa, rails used for the volume per switch
edges   = 500:200:1500;             % psi, pressure bins
figSize = [3.5 2.8];                % in

%% ------------------------------ Read the data ------------------------------
here = fileparts(mfilename('fullpath'));
files = {};                         % recordings without the ending _data.csv
for q = {fullfile('FINAL_DATA_AND_FIGURES', 'MODE_1', 'data'), fullfile('12_31_2026', 'data')}
    dd = fullfile(here, q{1});
    for kind = {'m1fix', 'm1auto'}
        l = dir(fullfile(dd, ['*_' kind{1} '_*_data.csv']));
        for i = 1:numel(l)
            stamp = sscanf(l(i).name, '%*8d_%d');               % hhmmss
            if stamp >= 15000, files{end+1} = fullfile(dd, strrep(l(i).name, '_data.csv', '')); end      %#ok<AGROW>
        end
    end
    fprintf('%4d recordings after %s\n', numel(files), dd);
end
if isempty(files), error('No mode 1 recordings found. Put this file in NEW BUILD DATA COLLECTION.'); end

C = cell(2, numel(edges)-1);        % cm^3 per MPa; row 1 = up, row 2 = down
for i = 1:numel(files)
    f = files{i};
    M = dlmread([f '_data.csv'], ',', 1, 0);
    t = M(:,1);  p = M(:,2);  w = abs(M(:,3));
    p = conv(p, ones(7,1)/7, 'same');
    fid = fopen([f '_coil_events.csv']);  e = textscan(fid, '%f%f%s%f', 'Delimiter', ',', 'HeaderLines', 1);  fclose(fid);
    for s = reshape([2*pairs-1; 2*pairs], 1, [])
        at = @(c, on) e{1}(find(e{2} == s & strncmp(e{3}, c, 3) & e{4} == on, 1));
        t1 = at('SSV', 1);  t2 = min(at('PRV', 1), at('SSV', 0)) + 0.045;
        if isempty(t1) || isempty(t2), continue, end
        k = find(t >= t1 + 0.09 & t < t2);          % SSV fully open, old rail still connected
        row = 2 - mod(s, 2);                        % odd switches go up
        for b = 1:numel(edges)-1
            j = k(p(k) >= edges(b) & p(k) < edges(b+1));
            if numel(j) < 12, continue, end
            oil = cumsum(w(j).*gradient(t(j)))/60*D;
            c = polyfit(p(j)*0.006894757, oil, 1);
            C{row, b}(end+1) = abs(c(1));
        end
    end
end

%% ------------------------------ Volume per switch ------------------------------
mid = (edges(1:end-1) + edges(2:end))/2*0.006894757;     % MPa
m = cellfun(@mean, C);  sd = cellfun(@std, C);  N = cellfun(@numel, C);
m(N < 3) = NaN;
frac = @(P, a) (exp(-(P-101325)/beta) + a*(P/101325).^(-1/1.4))/(1+a);
fprintf('\nOil volume per switch, 500 to 1500 psi\n');
names = {'up', 'down'};
for r = 1:2
    ok = ~isnan(m(r,:));
    vol = mean(m(r,ok))*diff(rails)/1e6;                 % bins of equal width
    fprintf('  measured, %-4s  %.2f cm^3  (%d of %d pressure bins)\n', names{r}, vol, sum(ok), numel(mid));
end
for a = airs
    fprintf('  %3.0f cm^3, %4.1f %% air  %.2f cm^3\n', V, 100*a, V*log(frac(rails(1),a)/frac(rails(2),a)));
end

%% ------------------------------ Draw ------------------------------
fg = figure('Color', 'w', 'Units', 'inches', 'Position', [1 1 figSize]);
if exist('theme') > 0, try, theme(fg, 'light'); catch, end, end      %#ok<EXIST>
ax = axes(fg);  hold(ax, 'on');
P = linspace(3.447, 10.342, 200);  g = [0.75 0.5 0.15];  h = [];  L = {};
for i = 1:numel(airs)
    c = -V*gradient(log(frac(P*1e6, airs(i))), P);      % = V/(effective bulk modulus), as in normal.slx
    h(end+1) = plot(ax, P, c, '-', 'Color', g(i)*[1 1 1], 'LineWidth', 1);      %#ok<AGROW>
    L{end+1} = sprintf('%g cm^3, %g%% air', V, 100*airs(i));                    %#ok<AGROW>
end
h(end+1) = errorbar(ax, mid, m(1,:), sd(1,:), 'o');
set(h(end), 'Color', [42 120 214]/255, 'MarkerFaceColor', [42 120 214]/255);
h(end+1) = errorbar(ax, mid, m(2,:), sd(2,:), 's');
set(h(end), 'Color', [200 90 30]/255, 'MarkerFaceColor', 'w');
L = [L {'Measured, up', 'Measured, down'}];
xlabel(ax, 'Chamber pressure (MPa)');  ylabel(ax, 'Oil moved (cm^3/MPa)');
ylim(ax, [0 0.32]);  grid(ax, 'on');  set(ax, 'FontName', 'Helvetica', 'FontSize', 8);
legend(ax, h, L, 'Location', 'northeast', 'FontSize', 7);
end
