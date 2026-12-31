%% maxon_run.m - run the Maxon through a speed profile and record it
% Needs the maxon_control firmware on the motor Pico. Close the VS Code serial
% monitor first (only one program can hold the port).
% Saves data/<time>_<runName>.csv and .mat (t_s, cmd_rpm, speed_rpm, current_a,
% enabled), then plots them. Ctrl+C at any time stops the motor.

%% Settings
port    = 'COM7';            % the motor Pico's port (not the valve Pico's)
runName = 'maxon';           % goes in the file name

% One row per step: [speed in rpm, seconds]. Negative = other direction.
% 0 holds the shaft still, NaN lets it coast.
profile = [  500  3
            1000  3
            1500  3 ];

ramp    = 2000;              % rpm per second between speeds (50..100000)
coastS  = 2;                 % s, keep recording after the motor is switched off
logHz   = 1000;              % samples per second (10..2000)
zeroFirst = true;            % shaft must be still: removes the speed and current offsets

%% Open the port
clear cleanup s              % release the port left open by an earlier run
fprintf('Ports: %s\n', strjoin(cellstr(serialportlist('available')), ', '));
s = serialport(port, 115200, 'Timeout', 0.5);
configureTerminator(s, 'LF');
setDTR(s, true);             % the Pico only talks once DTR is set
cleanup = onCleanup(@() closePort(s));
pause(1); flush(s);

r = ask(s, 'stop', 'MOTOR DISABLED', 3);
if isempty(strfind(r, 'MOTOR DISABLED'))
    error('No answer on %s. Wrong port, or maxon_control is not on this Pico?', port);
end
ask(s, sprintf('set log_hz %d', logHz), 'log_hz = ', 2);
ask(s, sprintf('set ramp %d', ramp), 'ramp = ', 2);
if zeroFirst, fprintf('%s\n', strtrim(ask(s, 'zero', 'Zeroed', 4))); end

%% Run. After an error the motor is stopped and the data so far is still saved.
rx = {}; runErr = []; stamp = datestr(now, 'yyyymmdd_HHMMSS');
try
    writeline(s, 'log on');
    rx{end+1} = collect(s, 0.5);
    for k = 1:size(profile, 1)
        if isnan(profile(k,1)), cmd = 'maxon off'; else, cmd = sprintf('maxon %d', round(profile(k,1))); end
        fprintf('  step %d of %d: %s for %g s\n', k, size(profile, 1), cmd, profile(k,2));
        writeline(s, cmd);
        [rx{end+1}, msg] = collect(s, profile(k,2)); %#ok<SAGROW>
        if ~isempty(msg), error('Pico: %s', msg); end
    end
    writeline(s, 'maxon off');
    rx{end+1} = collect(s, coastS);
catch runErr
    writeline(s, 'stop');
    fprintf(2, 'Stopped the motor. Saving what was recorded.\n');
end
writeline(s, 'log off');
rx{end+1} = readUntil(s, 'CSV_END[^\n]*\n', 20);

%% Save
lines = regexp([rx{:}], '\r?\n', 'split');
isData = ~cellfun(@isempty, regexp(lines, '^\d+,[-\d.]+,[-\d.]+,[-\d.]+,[01]$', 'once'));
if ~any(isData), if ~isempty(runErr), rethrow(runErr); end, error('No data came back.'); end
v = sscanf(strjoin(lines(isData), ','), '%f,', [5 Inf])';
t_s = v(:,1)/1e6; cmd_rpm = v(:,2); speed_rpm = v(:,3); current_a = v(:,4); enabled = v(:,5);

outDir = fullfile(fileparts(mfilename('fullpath')), 'data');
if ~exist(outDir, 'dir'), mkdir(outDir); end
base = fullfile(outDir, [stamp '_' runName]);
fid = fopen([base '.csv'], 'w');
fprintf(fid, 't_s,cmd_rpm,speed_rpm,current_a,enabled\n');
fprintf(fid, '%.6f,%.1f,%.1f,%.3f,%d\n', v' ./ [1e6; 1; 1; 1; 1]);
fclose(fid);
save([base '.mat'], 't_s', 'cmd_rpm', 'speed_rpm', 'current_a', 'enabled', 'profile', 'ramp', 'logHz');
fin = lines(strncmp(lines, 'CSV_END', 7));
if isempty(fin), warning('The recording is incomplete: its end never arrived.');
else, fprintf('%s\n', fin{1}); end
fprintf('Saved %d samples to %s.csv and .mat\n', numel(t_s), base);

%% Steady values: average over the last half of the time each step spent at its speed
fprintf('\n   command    speed   current\n');
tEdge = 0.5 + [0; cumsum(profile(:,2))];         % PC timing, within a few ms of the Pico's
for k = 1:size(profile, 1)
    i = find(t_s > tEdge(k) & t_s < tEdge(k+1) - 0.05 & enabled & abs(cmd_rpm - profile(k,1)) < 1);
    i = i(ceil(end/2)+1:end);
    if ~isempty(i)
        fprintf('%7.0f rpm %6.0f rpm %6.2f A\n', profile(k,1), mean(speed_rpm(i)), mean(current_a(i)));
    end
end

%% Plot
figure('Name', [stamp ' ' runName]);
ax1 = subplot(2,1,1); hold on; grid on
plot(t_s, speed_rpm, 'Color', [0 0.45 0.74]);
c = cmd_rpm; c(enabled == 0) = NaN;              % no command while the shaft coasts
plot(t_s, c, 'k--', 'LineWidth', 1);
ylabel('Speed (rpm)'); legend({'actual', 'command'}, 'Location', 'best');
ax2 = subplot(2,1,2); hold on; grid on
plot(t_s, current_a, 'Color', [0.85 0.33 0.10]);
ylabel('Current (A)'); xlabel('Time (s)');
linkaxes([ax1 ax2], 'x');

if ~isempty(runErr), rethrow(runErr); end
clear cleanup                                    % motor off, port free again

%% helpers
% Send a command and wait for the expected reply; error if the Pico refuses it.
function r = ask(s, cmd, want, maxS)
writeline(s, cmd);
r = readUntil(s, [regexptranslate('escape', want) '[^\n]*\n|(must be|Unknown|Busy)[^\n]*\n'], maxS);
if ~isempty(regexp(r, 'must be|Unknown|Busy', 'once')), error('Pico refused "%s": %s', cmd, strtrim(r)); end
end

function r = readUntil(s, pattern, maxS)
r = ''; t0 = tic;
while toc(t0) < maxS && isempty(regexp(r(max(1,end-400):end), pattern, 'once'))
    n = s.NumBytesAvailable;
    if n > 0, r = [r char(read(s, n, 'char'))]; else, pause(0.01); end %#ok<AGROW>
end
end

% Receive for the given time. Returns early, with msg set, if the motor was stopped
% or a command was refused.
function [r, msg] = collect(s, secs)
c = {}; msg = ''; tail = ''; t0 = tic;
while toc(t0) < secs
    n = s.NumBytesAvailable;
    if n == 0, pause(0.005); continue, end
    c{end+1} = char(read(s, n, 'char')); %#ok<AGROW>
    tail = [tail(max(1,end-200):end) c{end}];
    m = regexp(tail, '(MOTOR DISABLED|maxon must be|Busy|Unknown|Restarted)[^\n]*\n', 'match', 'once');
    if ~isempty(m), msg = strtrim(m); break, end
end
r = [c{:}];
end

function closePort(s)
try, writeline(s, 'stop'); pause(0.1); catch, end
delete(s);
end
