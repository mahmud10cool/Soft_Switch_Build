function capture_timing_sweep_mode1
%% capture_timing_sweep_mode1.m - MODE 1 at ONE Maxon speed, several valve timings, chamber only
% Needs the Pico W firmware from 2026-12-31 07:35 or later (soft_mode, p_max and the
% negative mode-1 ssv_to_prv, "[m1neg]" in its status). On older firmware the negative
% timings are skipped. Close the VS Code serial monitor first. This is a function: on
% Ctrl+C, an error or the end, all coils and the Maxon are off and soft_mode goes back to 2.
%
% For every entry of ssvToPrv (x every entry of prvToByp) it records "cycle a nSw" in mode 1:
%   ssv_to_prv >= 0: at the trigger the SSV centres, the PRV switches ssv_to_prv ms later.
%   ssv_to_prv <  0: at the trigger the PRV switches, the SSV centres |ssv_to_prv| ms later.
%   The bypass opens prv_to_byp ms after the PRV command (never before the SSV is centred).
% CAREFUL with negative values: the PRV disconnects the old rail while the pump is still
% pushing (up to ~|ssv_to_prv| + SSV delay), so the line between PRV and pump can spike or
% empty. The sensor is on the chamber, so p_max cannot see that line. The list runs in the
% order given: put the safe ones first. Any p_max trip or speed loss ends the sweep.
%
% Files: data/<time>_cycle_a_<n>_m1t<ssv_to_prv>_<prv_to_byp>_A<psi>_B<psi>psi_<rpm>rpm.*
% and data/<time>_timingsweep_mode1.mat. Plot: plot_timing_sweep_mode1 (runs at the end).

%% Settings
port        = 'COM7';
rpmCmd      = 600;                 % Maxon speed for every run
ssvToPrv    = [-20 -25 -30 -35];   % ms, mode 1 ssv_to_prv values, run in this order
prvToByp    = 30;                  % ms, PRV command -> bypass open (one value or a list)
nSw         = 4;                   % switches per run (2 up + 2 down); the plot shows pair 2
maxonSettle = 3;                   % s
pHz         = 1000;                % Hz
logCapacity = 20000;               % samples (Pico W)
outDir      = fullfile(fileparts(mfilename('fullpath')), 'data');
calN        = 4;                   % direct switches to measure the rails (Maxon off)

T = struct('byp_lead', 100, 'ssv_to_prv', 0, 'prv_dead', 0, 'motor', 400, 'byp_gap', 0, ...
           'dwell', 500, 'pullin', 200, 'prv_boost', 100, 'fast_off', 0, 'event_us', 100);
pMax    = 2000;                    % psi, chamber reading above this: Pico switches everything off
postMs  = 500;
eqLead  = 50;                      % ms
eqMin   = 50;                      % ms
eqBand  = 30;                      % psi

%% Checks and the list of timings
[g1, g2] = ndgrid(ssvToPrv, prvToByp);  runs = [g1(:), g2(:)];       % [ssv_to_prv, prv_to_byp]
tLog = (T.dwell + nSw*(T.byp_lead + T.motor + max(abs(ssvToPrv)) + max(prvToByp) + T.dwell) + postMs)/1000;
if tLog*pHz > logCapacity, pHz = max(10, floor(logCapacity/tLog/10)*10); end
if ~exist(outDir, 'dir'), mkdir(outDir); end

%% Port and settings
s = serialport(port, 115200, 'Timeout', 0.2);
cleanup = onCleanup(@() closePico(s));
configureTerminator(s, 'LF');
setDTR(s, true);
pause(2);  flush(s);  pullLines(s, true);
f = fieldnames(T);
for k = 1:numel(f), sendSet(s, f{k}, T.(f{k})); end
sendSet(s, 'p_hz', pHz);  sendSet(s, 'p_log', 1);  sendSet(s, 'eq_lead', eqLead);  sendSet(s, 'eq_min', eqMin);
status = command(s, 'status', 0.5);
if ~hasAny(status, {'PRV rail'}), error('No reply to "status" on %s', port); end
if ~hasAny(status, {'soft_mode'}), error('This Pico has no soft_mode: flash the newest valve_control_picow firmware'); end
if any(runs(:,1) < 0) && ~hasAny(status, {'[m1neg]'})
    fprintf(2, 'This firmware clamps negative mode-1 ssv_to_prv to 0: the negative timings are skipped. Reflash to run them.\n');
    runs = runs(runs(:,1) >= 0, :);
end
sendSet(s, 'soft_mode', 1);  sendSet(s, 'p_max', pMax);
listFile = fullfile(outDir, sprintf('%s_timingsweep_mode1.mat', timeStamp()));

%% Rails and torque zero, Maxon off
command(s, 'maxon off', 0.3);
sendSet(s, 'p_post', 100);
cal = nan(calN, 2);
for k = 1:calN
    r = 'ab';  r = r(2 - mod(k, 2));
    goRail(s, r);  R = readSensor(s);
    cal(k, :) = [r == 'a', R.psi];
end
railA = round(mean(cal(cal(:,1) == 1, 2)));  railB = round(mean(cal(cal(:,1) == 0, 2)));
goRail(s, 'a');  R0 = readSensor(s);
fprintf('Rails: A = %d psi, B = %d psi. Torque at rest: %.3f N m\n', railA, railB, R0.torque);
railTag = sprintf('A%d_B%dpsi', railA, railB);
sendSet(s, 'p_post', postMs);
sendSet(s, 'rail_a_psi', max(0, railA));  sendSet(s, 'rail_b_psi', max(0, railB));
sendSet(s, 'eq_band', min(eqBand, max(5, 0.1*abs(railB - railA))));
sendSet(s, 'ssv_auto', 1);

%% One run per timing, Maxon at rpmCmd throughout
list = struct('ssv_to_prv', {}, 'prv_to_byp', {}, 'file', {}, 'speed', {}, 'nBackstop', {});
rpm = sprintf('%d', rpmCmd);
setMaxon(s, rpm, maxonSettle);
for k = 1:size(runs, 1)
    fprintf('\n=== %d of %d: ssv_to_prv %d ms, prv_to_byp %d ms, Maxon %s rpm ===\n', k, size(runs, 1), runs(k, 1), runs(k, 2), rpm);
    sendSet(s, 'ssv_to_prv', runs(k, 1));  sendSet(s, 'prv_to_byp', runs(k, 2));
    stamp = timeStamp();
    try
        [raw, csv] = sequence(s, sprintf('cycle a %d', nSw), tLog + 120);
    catch err
        fprintf(2, '  %s\n  Sweep ends here.\n', err.message);
        command(s, 'stop', 0.3);
        break
    end
    [P, E] = parseRun(raw, csv);
    nBack = sum(~cellfun(@isempty, strfind(raw, 'backstop (motor')));
    [spd, held] = checkSpeed(P, rpmCmd);
    fprintf('  SSV centring: %d by pressure, %d by backstop. Chamber %.0f .. %.0f psi\n', nSw - nBack, nBack, min(P.psi), max(P.psi));
    T.ssv_to_prv = runs(k, 1);
    name = saveOne(outDir, stamp, nSw, sprintf('m1t%d_%d', runs(k, 1), runs(k, 2)), railTag, P, E, rpm, port, T, pHz, status, raw, ...
                   struct('rail_a_psi', railA, 'rail_b_psi', railB, 'pressure_sensor', 'chamber', ...
                          'torque_rest', R0.torque, 'soft_mode', 1, 'prv_to_byp', runs(k, 2), 'p_max', pMax, ...
                          'eq', struct('lead', eqLead, 'min', eqMin, 'band', eqBand)));
    list(end+1) = struct('ssv_to_prv', runs(k, 1), 'prv_to_byp', runs(k, 2), 'file', [name '.mat'], ...
                         'speed', spd, 'nBackstop', nBack); %#ok<AGROW>
    info = struct('rail_a_psi', railA, 'rail_b_psi', railB, 'torque_rest', R0.torque, 'rpm_cmd', rpmCmd, 'nSw', nSw, 'timing', T);
    save(listFile, 'list', 'info');
    if ~held, fprintf(2, '  Sweep ends here.\n'); break, end
    setMaxon(s, rpm, 0.5);                                 % still running; re-sent in case of a trip
end
command(s, 'maxon off', 0.3);
if ~isempty(list)
    fprintf('\nList: %s\n', listFile);
    plot_timing_sweep_mode1(listFile);
end
end

% Speed of a run; warns when the Maxon could not hold the command (current limit, ESCON trip).
% Checked over the last 0.3 s, after the last switch: the shaft always slows down DURING a
% mode 1 switch, and that is not a fault. spd is still the mean of the whole run.
function [spd, held] = checkSpeed(P, cmd)
spd = mean(P.rpm);
spdEnd = mean(P.rpm(P.t >= max(P.t) - 0.3));
fprintf('  Mean speed %.0f rpm, after the last switch %.0f rpm (command %d)\n', spd, spdEnd, cmd);
% The speed signal has the opposite sign and normally reads 5-8 % low, so compare sizes.
held = abs(spdEnd) >= 0.85*abs(cmd);
if ~held
    fprintf(2, '  The Maxon is not back at %d rpm after the last switch (%.0f measured): current limit or ESCON fault?\n', cmd, spdEnd);
end
end

% Estimate of the highest pressure in the line between PRV and pump: higher rail + the pressure
% the pump makes, from the torque peak against the mean (2*pi*T/D). Friction makes it rough.
function psi = linePressure(P, railHigh, Dcc)
q = movmean(P.nm, 9);
psi = railHigh + 2*pi*max(mean(q) - min(q), 0)/(Dcc*1e-6)/6894.757;
end

%% ================================ Sensor swap ================================
% Everything off, then wait for Enter. Returns false if you typed q.
function ok = swapSensor(s, from, to)
command(s, 'maxon off', 0.3);
command(s, 'stop', 0.3);                                   % all coils off, Maxon disabled
fprintf(['\n================================================================\n' ...
         ' MOVE THE SENSOR from the %s to the %s.\n' ...
         ' All coils are off and the Maxon is disabled.\n' ...
         ' With all coils off the bypass is CLOSED: the chamber can still hold pressure.\n' ...
         ' Before you loosen the sensor:\n' ...
         '   1. Shut off the pressure supply.\n' ...
         '   2. Relieve the pressure in the line you are opening, and in the chamber.\n' ...
         '   3. Check that the gauge reads zero.\n' ...
         ' Move the Trafag (same GP26 input), tighten it, turn the supply back on.\n' ...
         ' The script then helps you set the rails again.\n' ...
         '================================================================\n'], upper(from), upper(to));
a = lower(strtrim(input(' Press Enter when the sensor is on the new place (q = finish): ', 's')));
ok = ~strcmp(a, 'q');
pullLines(s, true);  flush(s);
end

%% ================================ Pressure check ================================
% Rail A to targetA, then rail B to targetB (NaN = only read it). After you change rail B,
% rail A is checked again. ask = true: wait for Enter first.
function [key, A, B] = setRails(s, targetA, targetB, tol, ask)
command(s, 'maxon off', 0.3);
sendSet(s, 'p_post', 100);
goRail(s, 'a');
key = '';
if ask
    key = lower(strtrim(input(sprintf('Set rail A to %.0f psi, then press Enter (s = skip, q = finish): ', targetA), 's')));
end
A = [];  B = [];
while isempty(key)
    [key, A] = checkRail(s, 'a', targetA, tol);
    if ~isempty(key), break, end
    [key, B, changed] = checkRail(s, 'b', targetB, tol);
    if ~isempty(key) || ~changed, break, end
end
end

% Read a rail until it is within tol of the target. target = NaN: only read it.
% key: '' = ok, 's' = skip this pressure, 'q' = finish. changed: you were asked to adjust it.
function [key, R, changed] = checkRail(s, rail, target, tol)
key = '';  changed = false;  name = upper(rail);
while true
    goRail(s, rail);
    R = readSensor(s);
    if R.drift > tol
        fprintf('  Rail %s is still moving, reading again ...\n', name);
        pause(2);  R = readSensor(s);
    end
    d = R.psi - target;
    if isnan(target), fprintf('  Rail %s = %.0f psi\n', name, R.psi); return, end
    if abs(d) <= tol, fprintf('  Rail %s = %.0f psi (%+.0f), ok\n', name, R.psi, d); return, end
    word = 'LOWER';  if d < 0, word = 'RAISE'; end
    fprintf(2, '  Rail %s = %.0f psi, target %.0f +- %d: %s it by about %.0f psi\n', name, R.psi, target, tol, word, abs(d));
    a = lower(strtrim(input('  Adjust it, then press Enter (u = use it as it is, s = skip, q = finish): ', 's')));
    if strcmp(a, 'u'), return, end
    if strcmp(a, 's') || strcmp(a, 'q'), key = a; return, end
    changed = true;
end
end

% Rail A during a run: last 100 ms before each switch that starts on rail A.
function aRun = railADuring(P, tStart, nSw)
aRun = [];
for n = 3:2:nSw
    m = P.t >= tStart(n) - 0.1 & P.t < tStart(n);
    if any(m), aRun(end+1) = mean(P.psi(m)); end %#ok<AGROW>
end
aRun = mean(aRun);
end

% Rail A during the run against what was measured before it. false = you want to repeat it.
function ok = driftOk(aRun, want, tol)
ok = true;
if abs(aRun - want) > tol
    fprintf(2, '  Rail A was %.0f psi during the run (expected %.0f +- %d).\n', aRun, want, tol);
    ok = ~strcmpi(strtrim(input('  Repeat this pressure? (y = yes, Enter = keep it): ', 's')), 'y');
else
    fprintf('  Rail A during the run: %.0f psi, ok\n', aRun);
end
end

% Mean of about 2 s of "p" readings. drift = second half minus first half.
function R = readSensor(s)
v = zeros(0, 3);
for k = 1:16
    l = command(s, 'p', 0.08);
    t = regexp(l, 'chamber\s+(-?[\d.]+) psi.*speed\s+(-?[\d.]+) rpm.*torque\s+(-?[\d.]+) N m', 'tokens', 'once');
    t = t(~cellfun(@isempty, t));
    if ~isempty(t), v(end+1,:) = str2double(t{1}); end %#ok<AGROW>
end
if size(v, 1) < 4, error('No pressure reading from the Pico'); end
h = floor(size(v, 1)/2);
R = struct('psi', mean(v(:,1)), 'drift', abs(mean(v(h+1:end,1)) - mean(v(1:h,1))), ...
           'rpm', mean(v(:,2)), 'torque', mean(v(:,3)));
end

% PRV to a rail with the SSV centred and the bypass open: chamber and rail are connected.
function goRail(s, rail)
sequence(s, ['direct ' rail], 30);
pause(1);
end

%% ================================ Runs ================================
% Rail run: single switches with the SSV times of the chamber run, laid on its time axis.
function [P, E, raw] = railRun(s, nSw, motorMs, tStart, rpm, settle, motorDefault)
sendSet(s, 'ssv_auto', 0);
raw = sequence(s, 'direct a', 30);
setMaxon(s, rpm, settle);
P = struct('t', [], 'psi', [], 'rpm', [], 'nm', []);
E = struct('t', [], 'no', [], 'coil', {cell(0, 1)}, 'on', []);
fprintf('  Recording %d switches ...\n', nSw);
rails = 'ba';
for n = 1:nSw
    r = rails(2 - mod(n, 2));                              % odd switches go to rail B
    sendSet(s, 'motor', motorMs(n));
    [rk, ck] = sequence(s, ['switch ' r], 60);
    raw = [raw; {sprintf('## switch %d to %s, motor %d ms', n, r, motorMs(n))}; rk]; %#ok<AGROW>
    [Pk, Ek] = parseRun(rk, ck);
    off = tStart(n) - min(Ek.t);                           % same start time as in the chamber run
    k = true(size(Pk.t));                                  % no overlap with the switch before or after
    if n > 1,   k = k & Pk.t + off >= tStart(n);  end
    if n < nSw, k = k & Pk.t + off < tStart(n+1); end
    P.t   = [P.t; Pk.t(k) + off];  P.psi = [P.psi; Pk.psi(k)];
    P.rpm = [P.rpm; Pk.rpm(k)];    P.nm  = [P.nm; Pk.nm(k)];
    E.t   = [E.t; Ek.t + off];     E.no  = [E.no; n*ones(size(Ek.t))];
    E.coil = [E.coil; Ek.coil];    E.on  = [E.on; Ek.on];
end
E.on = logical(E.on);
sendSet(s, 'motor', motorDefault);                         % back to the chamber-run backstop
end

% SSV time after both valves switched (the Pico's "motor") and start of every switch.
function [motorMs, tStart] = switchTimes(E, nSw)
motorMs = nan(1, nSw);  tStart = nan(1, nSw);
isSSV = strncmp(E.coil, 'SSV', 3);  isPRV = strncmp(E.coil, 'PRV', 3);
for n = 1:nSw
    e = E.no == n;
    a = min(E.t(e & isSSV & E.on));  b = min(E.t(e & isSSV & ~E.on));  c = min(E.t(e & isPRV & E.on));
    if isempty(a) || isempty(b) || isempty(c), error('Switch %d is missing in the coil log', n); end
    motorMs(n) = max(0, round(1000*(b - a)));              % mode 1: 'motor' counts from SSV on
    tStart(n)  = min(E.t(e));                              % bypass closes
end
end

% Save one recording with the same variables and names as capture_pair.m. Returns its name.
function name = saveOne(outDir, stamp, nSw, kind, railTag, P, E, maxonRpm, port, T, pHz, status, raw, extra)
speedAvg = mean(P.rpm);
col = 'chamber_psi';  if contains(kind, 'rail'), col = 'rail_psi'; end
offTag = '';  if strcmp(maxonRpm, 'off'), offTag = '_maxonoff'; end
name = sprintf('%s_cycle_a_%d_%s_%s_%.0frpm%s', stamp, nSw, kind, railTag, speedAvg, offTag);
info = struct('port', port, 'runCmd', sprintf('cycle a %d', nSw), 'timing', T, 'p_hz', pHz, ...
              'maxonRpm', maxonRpm, 'speed_avg_rpm', speedAvg, 'date', stamp);
f = fieldnames(extra);
for k = 1:numel(f), info.(f{k}) = extra.(f{k}); end
info.raw = raw;  info.status = status;
saveRun(fullfile(outDir, name), P, E, info, col);
fprintf('  Saved %s.*\n', name);
end

function saveRun(base, Pd, Ed, info, col)
P = table(Pd.t, Pd.psi, Pd.rpm, Pd.nm, 'VariableNames', {'t_s', col, 'speed_rpm', 'torque_nm'});
E = table(Ed.t, Ed.no, Ed.coil, Ed.on, 'VariableNames', {'t_s', 'switch_no', 'coil', 'on'});
save([base '.mat'], 'P', 'E', 'info');
writetable(P, [base '_data.csv']);  writetable(E, [base '_coil_events.csv']);
fid = fopen([base '_raw.txt'], 'w');  fprintf(fid, '%s\n', info.status{:}, info.raw{:});  fclose(fid);
end

function t = timeStamp()
t = datestr(now, 'yyyymmdd_HHMMSS'); %#ok<TNOW1,DATST>
end

%% ================================ Pico ================================
function closePico(s)
try, writeline(s, 'set soft_mode 2'); pause(0.1); catch, end   % back to the normal soft switch
try, writeline(s, 'stop'); pause(0.3); catch, end          % all coils off, Maxon disabled
try, delete(s); catch, end
end

function setMaxon(s, rpm, settle)
r = command(s, ['maxon ' rpm], 0.3);
if hasAny(r, {'Direction change'})
    command(s, 'maxon 0', 1);
    r = command(s, ['maxon ' rpm], 0.3);
end
if ~hasAny(r, {'Maxon disabled', 'ENABLED'}), error('Pico refused "maxon %s": %s', rpm, strjoin(r(:)', ' | ')); end
if ~strcmp(rpm, 'off')
    pause(settle);
    R = readSensor(s);
    fprintf('  Maxon %s: measured speed %.0f rpm\n', rpm, R.rpm);
end
end

function sendSet(s, name, value)
r = command(s, sprintf('set %s %d', name, round(value)), 0.15);
if ~hasAny(r, {sprintf('%s = %d', name, round(value))})
    error('Pico did not accept "set %s %d": %s', name, round(value), strjoin(r(:)', ' | '));
end
end

function yes = hasAny(lines, words)
yes = false;
for k = 1:numel(words), yes = yes || any(~cellfun(@isempty, strfind(lines, words{k}))); end
end

% Send one command and collect the reply until the port has been quiet for `quiet` seconds.
function lines = command(s, cmd, quiet)
writeline(s, cmd);
lines = cell(0, 1);  t0 = tic;  last = tic;
while toc(last) < quiet || (isempty(lines) && toc(t0) < 1)
    l = pullLines(s, false);
    if isempty(l), pause(0.01); else, lines = [lines; l]; last = tic; end %#ok<AGROW>
end
end

% Start a valve sequence and read its coil log and its CSV block.
function [raw, csv] = sequence(s, cmd, maxWait)
writeline(s, cmd);
raw = cell(0, 1);  csv = cell(0, 1);  inCSV = false;  t0 = tic;
while toc(t0) < maxWait
    l = pullLines(s, false);
    if isempty(l), pause(0.01); continue, end
    raw = [raw; l]; %#ok<AGROW>
    for k = 1:numel(l)
        if strncmp(l{k}, 'Busy', 4) || strncmp(l{k}, 'Unknown', 7)
            error('Pico, "%s": %s', cmd, l{k});
        elseif strncmp(l{k}, 'ALL VALVES OFF', 14)
            error('The Pico switched everything off: %s', l{k});
        elseif strncmp(l{k}, 'Already on rail', 15) || strncmp(l{k}, 'CSV_END', 7)
            return
        elseif strncmp(l{k}, 'CSV_BEGIN', 9)
            inCSV = true;
            if hasAny(l(k), {'truncated'}), warning('The Pico''s log was full: the end is missing'); end
        elseif inCSV && ~strncmp(l{k}, 't_us', 4)
            csv{end+1,1} = l{k}; %#ok<AGROW>
        end
    end
end
error('No complete recording from the Pico after "%s" (%d data lines in %.0f s)', cmd, numel(csv), maxWait);
end

% CSV lines -> P (time in s, pressure, speed, torque); coil log lines -> E.
function [P, E] = parseRun(raw, csv)
v = sscanf(sprintf('%s,', csv{:}), '%f,');
if isempty(v) || numel(v) ~= 4*numel(csv), error('The recording is empty or damaged'); end
v = reshape(v, 4, [])';
P = struct('t', v(:,1)/1e6, 'psi', v(:,2), 'rpm', v(:,3), 'nm', v(:,4));
raw = regexprep(raw, '^t =', '#0 t =');                    % lines without a switch number: 0
tok = regexp(raw, '^#(\d+)\s*t =\s*(-?\d+) us\s+(\w+)\s+(ON|off)$', 'tokens', 'once');
tok = tok(~cellfun(@isempty, tok));
if isempty(tok), error('No coil log in the recording'); end
tok = cellfun(@(c) reshape(c, 1, []), tok(:), 'UniformOutput', false);
tok = vertcat(tok{:});                                     % columns: switch, time, coil, ON/off
no  = str2double(tok(:,1));
E = struct('t', str2double(tok(:,2))/1e6, 'no', no, 'coil', {tok(:,3)}, 'on', strcmp(tok(:,4), 'ON'));
end

% Complete lines received so far; the partial rest is kept for the next call. reset = true clears it.
function lines = pullLines(s, reset)
persistent buf
if reset || isempty(buf), buf = ''; end
lines = cell(0, 1);
n = s.NumBytesAvailable;
if n > 0, buf = [buf, char(read(s, n, 'char'))]; end
nl = find(buf == char(10)); %#ok<CHARTEN>
if isempty(nl), return, end
parts = strsplit(buf(1:nl(end)-1), char(10), 'CollapseDelimiters', false); %#ok<CHARTEN>
buf   = buf(nl(end)+1:end);
parts = strtrim(regexprep(strtrim(parts(:)), '^(>\s*)+', ''));
lines = parts(~cellfun(@isempty, parts));
end
