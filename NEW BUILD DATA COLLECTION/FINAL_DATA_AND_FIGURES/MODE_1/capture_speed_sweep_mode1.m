function capture_speed_sweep_mode1
%% capture_speed_sweep_mode1.m - MODE 1 (pre/decompression) Maxon speed sweep
% Needs the 2026-12-31 Pico W firmware (soft_mode, prv_to_byp, p_max): reflash first.
% Close the VS Code serial monitor first. This is a function: on Ctrl+C, an error or the
% end, all coils and the Maxon are switched off and soft_mode goes back to 2.
%
% Mode 1, one switch (to the new rail): bypass closes -> byp_lead -> SSV shifts while the
% PRV is still on the OLD rail, so the Maxon pumps the chamber towards the new rail's
% pressure -> SSV centres when the chamber gets there (ssv_auto; 'motor' = backstop)
% -> ssv_to_prv -> PRV switches -> prv_to_byp (the PRV connects after ~105 ms) -> bypass
% opens -> dwell. Same SSV coil as mode 2, so the shaft turns the same way.
%
% Careful:
%   - p_max: the Pico switches EVERYTHING off as soon as the sensor reads above it. The
%     sweep then ends (the speeds done so far are still repeated on the rail).
%   - The sweep also ends when the Maxon doesn't hold the speed (current limit/ESCON trip).
%   - Start with a short speed list (e.g. speeds = 600) to see one run, then the rest.
%   - The rail sweep copies the SSV times; there the sensor is on the rail, so p_max
%     guards the rail, not the chamber.
%
%   0. Maxon off: rails A and B measured, torque at rest (the zero).
%   1. CHAMBER SWEEP, 2. sensor move (safety steps), 3. RAIL SWEEP, as capture_speed_sweep.m.
% Files: data/<time>_cycle_a_6_m1auto|m1rail_A<psi>_B<psi>psi_<rpm>rpm.* and the list
% data/<time>_speedsweep_mode1.mat (not picked up by the mode 2 plot scripts).
% Plot with plot_speed_sweep_mode1.m.

% FIXED TIMES (timesFrom): the pressure trigger cannot stop the pump in time at high speed
% (the pump stops ~100 ms after the trigger, the whole precompression takes ~80 ms at
% 1400 rpm). With timesFrom set, ssv_auto is off and every switch gets a fixed SSV time,
% learnt per speed and direction from an earlier mode 1 sweep: where the chamber went past
% the new rail, the SSV is centred earlier by (time of the peak - time it crossed the rail);
% where it stopped short, later by (missing psi / slope). Run it again with 'newest' to
% refine. Uses single switches (as the rail runs), so no reflash.

%% Settings
port        = 'COM7';
timesFrom   = 'newest';            % '' = pressure trigger (ssv_auto); 'newest' or a *_speedsweep_mode1.mat file = fixed times
corrGain    = 0;                   % 0 = repeat that sweep's SSV times as they are; 1 = correct them fully, 0.7 = in steps
minSsvMs    = 30;                  % ms, shortest SSV-on time allowed
speeds      = 600:100:1400;        % rpm commanded (one sign = one direction)
ssvToPrv    = -35*ones(size(speeds));   % ms, one per speed (whole ms), the same for all
maxLinePsi  = 3000;                % psi, go no faster when the ESTIMATED PRV-to-pump line peak is above this
doRail      = true;                % true: afterwards move the sensor and repeat it all on the rail
nSw         = 6;                   % switches per speed (3 up + 3 down)
tolPsi      = 20;                  % psi, rail check before the rail sweep
maxonSettle = 3;                   % s at each new speed
maxonLimit  = 1924;                % rpm
pHz         = 1000;                % Hz
logCapacity = 20000;               % samples (Pico W; Pico 2: 32000)
outDir      = fullfile(fileparts(mfilename('fullpath')), 'data');
calN        = 4;                   % direct switches to measure the rails
Dcc         = 0.8;                 % pump displacement, cc/rev (for that estimate)

% Mode 1: ssv_to_prv = SSV centre -> PRV switch (negative: PRV first, needs the newest firmware). motor = backstop for the pumping.
T = struct('byp_lead', 100, 'ssv_to_prv', ssvToPrv(1), 'prv_dead', 0, 'motor', 400, 'byp_gap', 0, ...
           'dwell', 500, 'pullin', 200, 'prv_boost', 100, 'fast_off', 0, 'event_us', 100);
prvToByp = 30;                     % ms, PRV switch -> bypass open (was 150; both valves take ~100 ms to respond)
pMax     = 2000;                   % psi, Pico switches everything off above this (0 = no limit)
pMaxRail = maxLinePsi;             % psi, the same limit in the RAIL runs: there the sensor sees the line spike
postMs  = 500;                     % ms recorded after the last switch
eqLead  = 50;                      % ms
eqMin   = 50;                      % ms
eqBand  = 30;                      % psi

%% Checks
if numel(ssvToPrv) ~= numel(speeds), error('ssvToPrv needs one value per speed'); end
if any(abs(speeds) > maxonLimit) || any(speeds ~= round(speeds)), error('speeds must be whole numbers up to %d', maxonLimit); end
if numel(unique(sign(speeds))) > 1, error('Keep all speeds in one direction'); end
tLog = (T.dwell + nSw*(T.byp_lead + T.motor + max(abs(ssvToPrv)) + T.prv_dead + prvToByp + T.dwell) + postMs)/1000;
if tLog*pHz > logCapacity
    pHz = max(10, floor(logCapacity/tLog/10)*10);
    fprintf('A run could last %.1f s: logging at %d Hz so it fits.\n', tLog, pHz);
end
if ~exist(outDir, 'dir'), mkdir(outDir); end

%% Port and settings
s = serialport(port, 115200, 'Timeout', 0.2);
cleanup = onCleanup(@() closePico(s));                     % Ctrl+C included
configureTerminator(s, 'LF');
setDTR(s, true);
pause(2);  flush(s);  pullLines(s, true);
f = fieldnames(T);
for k = 1:numel(f), sendSet(s, f{k}, T.(f{k})); end
sendSet(s, 'p_hz', pHz);  sendSet(s, 'p_log', 1);  sendSet(s, 'eq_lead', eqLead);  sendSet(s, 'eq_min', eqMin);
r = command(s, 'set soft_mode 1', 0.15);
if ~hasAny(r, {'soft_mode = 1'}), error('This Pico has no soft_mode: flash the 2026-12-31 valve_control_picow firmware'); end
sendSet(s, 'prv_to_byp', prvToByp);  sendSet(s, 'p_max', pMax);
status = command(s, 'status', 0.5);
if ~hasAny(status, {'PRV rail'}), error('No reply to "status" on %s', port); end
sumFile = fullfile(outDir, sprintf('%s_speedsweep_mode1.mat', timeStamp()));

%% 0. Rails and torque zero, Maxon off
command(s, 'maxon off', 0.3);
sendSet(s, 'p_post', 100);
cal = nan(calN, 2);                                       % [rail (1 = A), psi]
for k = 1:calN
    r = 'ab';  r = r(2 - mod(k, 2));                        % a, b, a, b
    goRail(s, r);  R = readSensor(s);
    cal(k, :) = [r == 'a', R.psi];
    fprintf('  rail %s: %.0f psi\n', upper(r), R.psi);
end
railA = round(mean(cal(cal(:,1) == 1, 2)));  railB = round(mean(cal(cal(:,1) == 0, 2)));
goRail(s, 'a');  R0 = readSensor(s);
fprintf('Rails: A = %d psi, B = %d psi. Torque at rest (Maxon off): %.3f N m\n', railA, railB, R0.torque);
railTag = sprintf('A%d_B%dpsi', railA, railB);
sweep = struct('speed_cmd', num2cell(speeds), 'ssv_to_prv', num2cell(ssvToPrv), 'speed_chamber', NaN, 'speed_rail', NaN, ...
               'chamber_file', '', 'rail_file', '', 'motorMs', [], 'tStart', [], 'nBackstop', NaN);
saveList();

%% Fixed times from an earlier sweep (before anything moves)
fix = [];
if ~isempty(timesFrom)
    refFile = timesFrom;
    if strcmpi(refFile, 'newest')
        d = dir(fullfile(outDir, '*_speedsweep_mode1.mat'));
        d = d(~strcmp(fullfile(outDir, {d.name}), sumFile));
        if isempty(d), error('No earlier *_speedsweep_mode1.mat to learn the times from'); end
        [~, o] = sort([d.datenum], 'descend');  refFile = '';
        for i = o                                          % newest one that has recordings
            Lr = load(fullfile(outDir, d(i).name));
            if any(~cellfun(@isempty, {Lr.sweep.chamber_file})), refFile = fullfile(outDir, d(i).name); break, end
        end
        if isempty(refFile), error('No mode 1 sweep with recordings to take the times from'); end
    elseif ~exist(refFile, 'file'), refFile = fullfile(outDir, refFile);
    end
    Lr = load(refFile);
    fprintf('Fixed SSV times learnt from %s\n', refFile);
    [~, timesFrom] = fileparts(refFile);                   % the real file name goes into the records
    fix = struct('motor', cell(1, numel(speeds)), 'tStart', [], 'ssvMs', []);
    for k = 1:numel(speeds)
        j = find([Lr.sweep.speed_cmd] == speeds(k) & ~cellfun(@isempty, {Lr.sweep.chamber_file}), 1);
        if isempty(j), fprintf(2, '  %d rpm is not in that sweep: skipped\n', speeds(k)); continue, end
        [ssvMs, tSt] = learnTimes(fullfile(outDir, Lr.sweep(j).chamber_file), nSw, corrGain, minSsvMs);
        fix(k).ssvMs = ssvMs;  fix(k).tStart = tSt;
        fix(k).motor = max(0, ssvMs + min(0, ssvToPrv(k)));     % 'motor' counts to the PRV command when ssv_to_prv < 0
        fprintf('  %4d rpm: SSV on for %s ms (up, down, ...)\n', speeds(k), mat2str(ssvMs));
    end
end

%% 1. Chamber sweep
sendSet(s, 'p_post', postMs);
sendSet(s, 'rail_a_psi', max(0, railA));  sendSet(s, 'rail_b_psi', max(0, railB));
sendSet(s, 'eq_band', min(eqBand, max(5, 0.1*abs(railB - railA))));
sendSet(s, 'motor', T.motor);  sendSet(s, 'ssv_auto', 1);
for k = 1:numel(speeds)
    rpm = sprintf('%d', speeds(k));
    fprintf('\n=== CHAMBER %d of %d: Maxon %s rpm, ssv_to_prv %d ms ===\n', k, numel(speeds), rpm, ssvToPrv(k));
    T.ssv_to_prv = ssvToPrv(k);  sendSet(s, 'ssv_to_prv', T.ssv_to_prv);
    setMaxon(s, rpm, maxonSettle);
    stamp = timeStamp();
    kind = 'm1auto';
    try
        if isempty(fix)
            [raw, csv] = sequence(s, sprintf('cycle a %d', nSw), tLog + 120);
            [P, E] = parseRun(raw, csv);
        else
            if isempty(fix(k).motor), continue, end
            kind = 'm1fix';
            sendSet(s, 'p_post', T.dwell);
            [P, E, raw] = railRun(s, nSw, fix(k).motor, fix(k).tStart, rpm, 0, T.motor);   % fixed times, ssv_auto off
            sendSet(s, 'p_post', postMs);
        end
    catch err
        fprintf(2, '  %s\n  Chamber sweep ends here: %d rpm and above are left out.\n', err.message, speeds(k));
        command(s, 'stop', 0.3);  pullLines(s, true);  flush(s);
        break
    end
    [motorMs, tStart] = switchTimes(E, nSw);
    nBack = sum(~cellfun(@isempty, strfind(raw, 'backstop (motor')));
    fprintf('  SSV centring: %d by pressure, %d by the %d ms backstop\n', nSw - nBack, nBack, T.motor);
    [spd, held] = checkSpeed(P, speeds(k));
    % mode 1: the chamber reading itself is the pressure to watch (p_max acts inside the switch)
    fprintf('  Highest chamber reading %.0f psi, lowest %.0f psi\n', max(P.psi), min(P.psi));
    name = saveOne(outDir, stamp, nSw, kind, railTag, P, E, rpm, port, T, pHz, status, raw, ...
                   struct('rail_a_psi', railA, 'rail_b_psi', railB, 'pressure_sensor', 'chamber', ...
                          'torque_rest', R0.torque, 'motorMs', motorMs, 'cal', cal, ...
                          'soft_mode', 1, 'prv_to_byp', prvToByp, 'p_max', pMax, 'times_from', timesFrom, ...
                          'eq', struct('lead', eqLead, 'min', eqMin, 'band', eqBand)));
    if ~held                                               % saved, but not repeated on the rail
        fprintf(2, '  Chamber sweep ends here: %d rpm and above are left out.\n', speeds(k));
        break
    end
    sweep(k).speed_chamber = spd;  sweep(k).chamber_file = [name '.mat'];
    sweep(k).motorMs = motorMs;  sweep(k).tStart = tStart;  sweep(k).nBackstop = nBack;
    saveList();
    pLine = linePeak(P, tStart, Dcc);
    fprintf('  Estimated line peak (PRV to pump, down switches): about %.0f psi\n', pLine);
    if pLine > maxLinePsi
        fprintf(2, '  Above maxLinePsi (%d): no faster speeds.\n', maxLinePsi);
        break
    end
end
command(s, 'maxon off', 0.3);

%% 2. Move the sensor
if ~doRail
    fprintf('\nChamber sweep done. List: %s\nParameters: %s\n', sumFile, strrep(sumFile, '.mat', '_parameters.txt'));
    if any(~cellfun(@isempty, {sweep.chamber_file})), plot_speed_sweep_overlay_mode1(sumFile); end
    return
end
if all(cellfun(@isempty, {sweep.chamber_file})), fprintf(2, 'No usable chamber run: nothing to repeat on the rail.\n'); return, end
if ~swapSensor(s, 'chamber', 'rail'), return, end

%% 3. Rail sweep
fprintf('\n--- Rail check (sensor on the RAIL): should be A %d, B %d psi ---\n', railA, railB);
[key, Ar, Br] = setRails(s, railA, railB, tolPsi, false);
if ~isempty(key), return, end
goRail(s, 'a');  R1 = readSensor(s);
fprintf('Torque at rest before the rail sweep: %.3f N m\n', R1.torque);
sendSet(s, 'p_max', pMaxRail);
for k = 1:numel(speeds)
    if isempty(sweep(k).chamber_file), continue, end
    rpm = sprintf('%d', speeds(k));
    fprintf('\n=== RAIL %d of %d: Maxon %s rpm, ssv_to_prv %d ms ===\n', k, numel(speeds), rpm, ssvToPrv(k));
    T.ssv_to_prv = ssvToPrv(k);  sendSet(s, 'ssv_to_prv', T.ssv_to_prv);
    stamp = timeStamp();
    sendSet(s, 'p_post', T.dwell);
    try
        [P, E, raw] = railRun(s, nSw, max(0, sweep(k).motorMs + min(0, T.ssv_to_prv)), sweep(k).tStart, rpm, maxonSettle, T.motor);
    catch err
        fprintf(2, '  %s\n  Rail sweep ends here.\n', err.message);
        command(s, 'stop', 0.3);
        break
    end
    spd = checkSpeed(P, speeds(k));
    fprintf('  Highest line reading %.0f psi, lowest %.0f psi\n', max(P.psi), min(P.psi));
    name = saveOne(outDir, stamp, nSw, 'm1rail', railTag, P, E, rpm, port, T, pHz, status, raw, ...
                   struct('rail_a_psi', railA, 'rail_b_psi', railB, 'pressure_sensor', 'rail', 'p_max', pMaxRail, ...
                          'rail_a_psi_railsensor', Ar.psi, 'rail_b_psi_railsensor', Br.psi, ...
                          'torque_rest', R1.torque, 'motorMs', sweep(k).motorMs, ...
                          'chamber_file', sweep(k).chamber_file));
    sweep(k).speed_rail = spd;  sweep(k).rail_file = [name '.mat'];
    saveList();
end
command(s, 'maxon off', 0.3);
fprintf('\nDone. List: %s\nParameters: %s\n', sumFile, strrep(sumFile, '.mat', '_parameters.txt'));
plot_speed_sweep_overlay_mode1(sumFile);

    function saveList()
        info = struct('soft_mode', 1, 'prv_to_byp', prvToByp, 'p_max', pMax, ...
                      'rail_a_psi', railA, 'rail_b_psi', railB, 'torque_rest', R0.torque, ...
                      'timing', T, 'eq_lead', eqLead, 'eq_min', eqMin, 'eq_band', eqBand, 'nSw', nSw, 'p_hz', pHz);
        save(sumFile, 'sweep', 'info');
        writeParams(strrep(sumFile, '.mat', '_parameters.txt'), sweep, info, port, maxonSettle, pMaxRail, maxLinePsi, ...
                    timesFrom, corrGain, minSsvMs, doRail);
    end
end

% All settings, timings and speeds of the sweep in a readable text file. Rewritten after every run.
function writeParams(file, sweep, info, port, settle, pMaxRail, maxLinePsi, timesFrom, corrGain, minSsvMs, doRail)
fid = fopen(file, 'w');
if fid < 0, warning('Could not write %s', file); return, end
if isempty(timesFrom), timesFrom = 'pressure trigger (ssv_auto)'; end
fprintf(fid, 'MODE 1 SPEED SWEEP - PARAMETERS\nLast updated: %s\n', datestr(now, 'yyyy-mm-dd HH:MM:SS')); %#ok<TNOW1,DATST>
fprintf(fid, '\nMEASURED BEFORE THE SWEEP\n');
fprintf(fid, '  %-14s %8.0f  psi\n', 'rail A', info.rail_a_psi, 'rail B', info.rail_b_psi);
fprintf(fid, '  %-14s %8.3f  N m, Maxon off (not subtracted from the data)\n', 'torque at rest', info.torque_rest);
fprintf(fid, '\nTIMING (ms unless noted; the same for every speed)\n');
T = info.timing;
rows = {'byp_lead',   T.byp_lead,   'bypass closes -> SSV shifts'; ...
        'prv_to_byp', info.prv_to_byp, 'PRV command -> bypass opens (never before the SSV-off command)'; ...
        'prv_dead',   T.prv_dead,   'old PRV coil off -> new PRV coil on'; ...
        'byp_gap',    T.byp_gap,    'SSV centres -> bypass may open'; ...
        'dwell',      T.dwell,      'pause on the new rail'; ...
        'motor',      T.motor,      'backstop, only used with the pressure trigger'; ...
        'pullin',     T.pullin,     'full coil power at switch-on'; ...
        'prv_boost',  T.prv_boost,  'PRV switch-on boost'; ...
        'fast_off',   T.fast_off,   'reverse pulse at switch-off'; ...
        'event_us',   T.event_us,   'us, event pulse length'; ...
        'eq_lead',    info.eq_lead, 'pressure trigger only'; ...
        'eq_min',     info.eq_min,  'pressure trigger only'; ...
        'eq_band',    info.eq_band, 'psi, pressure trigger only'};
for i = 1:size(rows, 1), fprintf(fid, '  %-14s %8g  %s\n', rows{i, :}); end
fprintf(fid, '\nRUN SETTINGS\n');
rows = {'soft_mode',   info.soft_mode, '1 = precompression / decompression'; ...
        'switches',    info.nSw,       'per speed (odd = to rail B, even = to rail A)'; ...
        'logging',     info.p_hz,      'Hz'; ...
        'maxon settle', settle,        's at each speed before the run'; ...
        'p_max',       info.p_max,     'psi, everything off above this (chamber runs)'; ...
        'p_max rail',  pMaxRail,       'psi, the same in the rail runs'; ...
        'maxLinePsi',  maxLinePsi,     'psi, no faster speeds above this estimated line peak'; ...
        'corrGain',    corrGain,       'share of the SSV time correction (0 = times repeated as they were)'; ...
        'minSsvMs',    minSsvMs,       'ms, shortest SSV-on time allowed'; ...
        'rail runs',   double(doRail), '1 = yes, 0 = no'};
for i = 1:size(rows, 1), fprintf(fid, '  %-14s %8g  %s\n', rows{i, :}); end
fprintf(fid, '  %-14s %s\n', 'SSV times from', timesFrom, 'port', port);
fprintf(fid, '\nPER SPEED (SSV on = SSV-on to SSV-off command; ssv_to_prv < 0 = PRV command that long before SSV off)\n');
fprintf(fid, '  %7s  %10s  %10s  %10s  %11s  %8s   %s\n', 'rpm set', 'ssv_to_prv', 'SSV on up', 'SSV on dn', 'rpm chamber', 'rpm rail', 'SSV on, every switch (ms)');
for i = 1:numel(sweep)
    w = sweep(i);  up = NaN;  dn = NaN;
    if ~isempty(w.motorMs), up = median(w.motorMs(1:2:end));  dn = median(w.motorMs(2:2:end)); end
    fprintf(fid, '  %7d  %10d  %10.0f  %10.0f  %11.0f  %8.0f   %s\n', w.speed_cmd, w.ssv_to_prv, up, dn, ...
            w.speed_chamber, w.speed_rail, mat2str(w.motorMs));
end
fprintf(fid, '  NaN = not recorded (yet). rpm chamber / rail = mean measured speed of the whole run.\n\nFILES\n');
for i = 1:numel(sweep)
    fprintf(fid, '  %4d rpm  chamber: %s\n            rail:    %s\n', sweep(i).speed_cmd, sweep(i).chamber_file, sweep(i).rail_file);
end
fclose(fid);
end

% Fixed SSV-on times (ms, one per switch) learnt from an earlier mode 1 chamber recording.
% Per switch: the pump stops a fixed delay after the SSV-off command, so to stop when the
% chamber reaches the new rail the SSV goes off earlier by (peak time - crossing time); if it
% stopped short, later by (missing psi / slope at the end). Median per direction.
function [ssvMs, tStart] = learnTimes(file, nSw, gain, minMs)
S = load(file);  P = S.P;  E = S.E;  t = P.t_s;  p = P.chamber_psi;
trq = movmean(P.torque_nm, 5);  trq = abs(trq - median(trq));   % 0 = usual friction level
ra = S.info.rail_a_psi;  rb = S.info.rail_b_psi;
coil = cellstr(E.coil);  on = logical(E.on);  no = E.switch_no;
new = nan(1, nSw);  tStart = nan(1, nSw);  toB = false(1, nSw);
for n = 1:nSw
    e = no == n;
    iOn = find(e & strncmp(coil, 'SSV', 3) & on, 1);  iOff = find(e & strncmp(coil, 'SSV', 3) & ~on, 1);
    iPrv = find(e & strncmp(coil, 'PRV', 3) & on, 1);
    if isempty(iOn) || isempty(iOff) || isempty(iPrv), continue, end
    tStart(n) = min(E.t_s(e));
    tOn = E.t_s(iOn);  tOff = E.t_s(iOff);
    toB(n) = lower(coil{iPrv}(end)) == 'b';
    p1 = ra;  p0 = rb;  if toB(n), p1 = rb; p0 = ra; end
    dirn = sign(p1 - p0);
    m = find(t >= tOn & t <= tOff + 0.12);
    if numel(m) < 50, continue, end
    tm = t(m);
    q = movmean(dirn*(p(m) - p1), 5);                      % < 0: not there yet, > 0: past the new rail
    [~, iS] = max(trq(m));  tStop = tm(iS);                % the pump stops: torque peak
    if tStop < tOff, continue, end                         % no clear torque peak
    iX = find(q(1:iS) >= 0, 1);
    if ~isempty(iX)
        tCross = tm(iX);                                   % went past
    else                                                   % stopped short: continue at its slope
        j = tm >= tStop - 0.035 & tm <= tStop - 0.005;
        c = polyfit(tm(j) - tStop, q(j), 1);
        tCross = tStop + min(0.1, max(0, -c(2)/max(c(1), 1e3)));
    end
    new(n) = 1000*((tOff - tOn) + gain*(tCross - tStop));
end
up = median(new(toB), 'omitnan');  dn = median(new(~toB), 'omitnan');
ssvMs = round(max(minMs, up))*toB + round(max(minMs, dn))*~toB;
if any(isnan(ssvMs)) || any(isnan(tStart)), error('Could not learn the times from %s', file); end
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

% Rough estimate of the highest pressure in the line between PRV and pump. On the switches to
% rail A the pump moves oil from the chamber into that line, so line = chamber + 2*pi*T/D, with
% T the shaft torque beyond its usual (friction) level. Pump friction and inertia are ignored.
function psi = linePeak(P, tStart, Dcc)
q = movmean(P.nm, 9);
dp = 2*pi*abs(q - median(q))/(Dcc*1e-6)/6894.757;
m = false(size(P.t));
for n = 2:2:numel(tStart), m = m | (P.t >= tStart(n) & P.t < tStart(n) + 0.6); end
psi = max(P.psi(m) + dp(m));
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
try, writeline(s, 'set p_max 2000'); pause(0.1); catch, end    % back to the usual limit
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
