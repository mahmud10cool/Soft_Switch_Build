%% capture_run_auto.m - like capture_run.m, but the SSV centres by itself as soon as the
%% chamber reaches the new rail's pressure (firmware ssv_auto, needs the 2026-12-28 firmware).
% Rail pressures are not measured on the Pico. With calRails = true the script first does
% calN direct switches (SSV centred, bypass open, so the chamber sits on the rail), averages
% the settled chamber pressure on each rail, and uses those as rail_a_psi / rail_b_psi.
% 'motor' becomes the longest the SSV may stay shifted (backstop). The serial log shows
% "EQ trigger" (pressure reached) or "EQ backstop" (motor time used up) for each switch.
% Files are named <time>_cycle_a_10_auto.*, so plot_cycle.m can open them.
% Close the VS Code serial monitor first (only one program can hold the port).
% TEMPORARY control + DAQ firmware (pico_valve_control_today): logs chamber pressure,
% Maxon speed and Futek torque. Saves data/<time>_<cmd>_raw.txt, _data.csv, _coil_events.csv
% and .mat, then plots. runCmd can also be "rec 5000" (log 5 s, no valve moves).
%
% With nDirect > 0 it then does nDirect alternating DIRECT (throttled) switches from
% the same start rail and saves them as data/<time>_directs_<rail>_<n>.* (the name has
% no "_cycle_", so plot_cycle.m still opens the soft-switch recording). The firmware
% runs each direct switch as its own sequence: each gets its own SYNC, its log runs
% for 'dwell' after the switch, and the next one starts after its data has arrived.

%% Settings
port     = "COM7";                 % Pico's port (Device Manager / serialportlist)
runCmd   = "cycle a 10";           % switch a|b, direct a|b, cycle a|b [n] or rec <ms>
nDirect  = 0;                      % direct switches after runCmd (0 = none)
pHz      = 1000;                   % Hz, logging rate (lowered automatically if the run won't fit)
maxWait  = 300;                    % s, give up after this long
outDir   = fullfile(fileparts(mfilename("fullpath")), "data");
extra    = "";                     % any other commands to send first, e.g. ["set hold 100"]

% Maxon (ESCON wires on this Pico: GP0 speed, GP1 direction, GP18 enable)
maxonRpm    = "off";   % speed during the run, e.g. 1000 or -800 (other direction);
                       % 0 = speed loop on, shaft HELD still; "off" = disabled, shaft coasts
maxonSettle = 3;       % s to wait after setting the speed, before the run starts
maxonAfter  = "off";   % after the run: "off" = disable (coast), "keep" = leave it running
maxonLimit  = 1924;    % rpm, highest the firmware accepts (filter + 3.24 V; see status)

% Timing (all sent with "set" before every run; limits are the firmware's).
% One soft switch: bypass closed -> byp_lead -> SSV shift -> ssv_to_prv -> PRV
%   -> motor -> SSV centre -> byp_gap -> bypass open -> dwell -> next switch
% One direct switch: SSV centred + bypass open, PRV to the other rail -> dwell
T = struct();
T.byp_lead   = 50;     % ms   0..5000     bypass closed -> SSV shift
T.ssv_to_prv = 50;     % ms  -5000..60000 SSV shift -> PRV switch (negative: PRV first)
T.prv_dead   = 0;      % ms   0..5000     old PRV coil off -> new PRV coil on
T.motor      = 350;   % ms   0..600000   SSV+PRV switched -> SSV centre AT THE LATEST (backstop)
T.byp_gap    = 0;      % ms   0..5000     SSV centre -> bypass open
T.dwell      = 500;    % ms   10..600000  bypass open -> next switch (direct: max 10000)
T.pullin     = 200;    % ms   0..10000    SSV/bypass full voltage before hold
T.prv_boost  = 100;    % ms   0..300      PRV switch-on boost
T.fast_off   = 0;      % ms   0..20       reverse pulse at coil switch-off (0 = off)
T.p_post     = 500;    % ms   0..10000    keep logging after the sequence ends
T.event_us   = 100;    % us   1..10000    EVENT pulse width



% Pressure-triggered SSV centring (sent with "set" too)
A = struct();
% Manual
A.ssv_auto   = 0;      %      0..1        1 = centre the SSV when the chamber reaches the rail psi
calRails     = false;   % measure the rails first with direct switches (false = use the two values below)

% Auto
% A.ssv_auto   = 1;      %      0..1        1 = centre the SSV when the chamber reaches the rail psi
% calRails     = true;   % measure the rails first with direct switches (false = use the two values below)
calN         = 4;      % direct switches for that (a, b, a, b, ...; at least 2)
calHoldMs    = 1500;   % ms to record after each one (100..10000)
calAvgMs     = 500;    % ms at the end of each record that are averaged (the settled part)
A.rail_a_psi = 0;      % psi  0..10000    rail A, only used if calRails = false
A.rail_b_psi = 500;    % psi  0..10000    rail B, only used if calRails = false
A.eq_band    = 30;     % psi  0..2000     centre when this close to the rail psi
A.eq_lead    = 50;     % ms   0..300      centre this much early, from the pressure slope (SSV delay)
A.eq_min     = 130;     % ms   0..2000     start watching this long after SSV + PRV switched
limA = struct("ssv_auto",[0 1], "rail_a_psi",[0 10000], "rail_b_psi",[0 10000], ...
    "eq_band",[0 2000], "eq_lead",[0 300], "eq_min",[0 2000]);

lim = struct("byp_lead",[0 5000], "ssv_to_prv",[-5000 60000], "prv_dead",[0 5000], ...
    "motor",[0 600000], "byp_gap",[0 5000], "dwell",[10 600000], "pullin",[0 10000], ...
    "prv_boost",[0 300], "fast_off",[0 20], "p_post",[0 10000], "event_us",[1 10000]);
logCapacity = 20000;               % samples the Pico can hold (D_LOG_MAX_SAMPLES)

%% Check the timing, the Maxon setting and that the log will hold the whole run
maxonRpm = string(maxonRpm);
if maxonRpm ~= "off"
    r = str2double(maxonRpm);
    if isnan(r) || r ~= round(r) || abs(r) > maxonLimit
        error("maxonRpm must be ""off"" or a whole number from -%d to %d", maxonLimit, maxonLimit);
    end
end
if ~any(string(maxonAfter) == ["off", "keep"]), error("maxonAfter must be ""off"" or ""keep"""); end
for f = string(fieldnames(A))'
    v = A.(f);
    if v ~= round(v) || v < limA.(f)(1) || v > limA.(f)(2)
        error("%s = %g is outside %d..%d (whole numbers only)", f, v, limA.(f)(1), limA.(f)(2));
    end
end
for f = string(fieldnames(T))'
    v = T.(f);
    if v ~= round(v) || v < lim.(f)(1) || v > lim.(f)(2)
        error("%s = %g is outside %d..%d (whole numbers only)", f, v, lim.(f)(1), lim.(f)(2));
    end
end
if nDirect > 0 && T.dwell > 10000
    error("dwell must be <= 10000 ms for the direct switches (it is their p_post)");
end
tSwitch = T.byp_lead + abs(T.ssv_to_prv) + T.prv_dead + T.motor + T.byp_gap;   % ms
tok = string(regexp(runCmd, "^\s*(\w+)\s*([ab])?\s*(\d*)", "tokens", "once"));   % [cmd rail number]
if isempty(tok), tok = ["" "" ""]; end
num = str2double(tok(end));                            % NaN if no number given
startRail = "a"; if any(tok == "b"), startRail = "b"; end
switch tok(1)
    case "cycle"
        if isnan(num), num = 10; end                   % firmware default 'cycles'
        tRun = T.dwell + num * (tSwitch + T.dwell);    % move to the start rail, then n switches
    case "switch", tRun = tSwitch;
    case "direct", tRun = T.byp_gap + T.prv_dead;
    case "rec",    tRun = num;
    otherwise,     tRun = 0;
end
tLog = (tRun + T.p_post) / 1000;                      % s to record
if tLog * pHz > logCapacity
    newHz = max(10, floor(logCapacity / tLog / 10) * 10);
    fprintf("Run lasts about %.1f s: %d Hz would need %d samples (Pico holds %d).\n", ...
            tLog, pHz, ceil(tLog * pHz), logCapacity);
    fprintf("Logging at %d Hz instead.\n", newHz);
    pHz = newHz;
else
    fprintf("Run lasts about %.1f s, logging at %d Hz (%d of %d samples).\n", ...
            tLog, pHz, ceil(tLog * pHz), logCapacity);
end
if tLog > maxWait - 30, maxWait = ceil(tLog) + 120; end
setup = ["set p_hz " + pHz; "set p_log 1"];
for f = string(fieldnames(T))', setup(end+1) = "set " + f + " " + T.(f); end %#ok<SAGROW>
for f = string(fieldnames(A))', setup(end+1) = "set " + f + " " + A.(f); end %#ok<SAGROW>
setup = [setup; extra(:)];
setup = setup(setup ~= "");

%% Open port
% The Pico ends each reply with a "> " prompt that has no newline, so the script
% reads raw characters and splits lines itself instead of using readline.
clear cleanup s                    % release the port left open by an earlier run
fprintf("Ports: %s\n", strjoin(serialportlist("available"), ", "));
s = serialport(port, 115200, "Timeout", 0.2);
configureTerminator(s, "LF");
setDTR(s, true);                   % Pico USB serial only sends once DTR is set
cleanup = onCleanup(@() delete(s));
pause(2); flush(s);

buf = "";
[~, buf] = sendSettings(s, buf, setup);
writeline(s, "status"); [statusTxt, buf] = readQuiet(s, buf, 0.5);
if ~any(contains(statusTxt, "PRV rail"))
    error("No reply to ""status"" on %s. Wrong port, or the new firmware isn't flashed?", port);
end
if ~isfolder(outDir), mkdir(outDir); end
stamp = string(datetime("now","Format","yyyyMMdd_HHmmss"));

%% Maxon speed for the run
% The firmware refuses a direction change while running, so it goes through 0 first.
writeline(s, "maxon " + maxonRpm); [mr, buf] = readQuiet(s, buf, 0.3);
if any(contains(mr, "Direction change"))
    writeline(s, "maxon 0"); [~, buf] = readQuiet(s, buf, 1.0);
    writeline(s, "maxon " + maxonRpm); [mr, buf] = readQuiet(s, buf, 0.3);
end
if any(contains(mr, ["maxon needs", "Direction change", "Unknown", "Busy"]))
    error("Pico refused ""maxon %s"": %s", maxonRpm, strjoin(mr, " | "));
end
fprintf("%s\n", strjoin(mr(contains(mr, "Maxon")), newline));
if maxonRpm ~= "off" && maxonSettle > 0
    fprintf("Waiting %g s for the speed to settle...\n", maxonSettle); pause(maxonSettle);
    writeline(s, "p"); [pr, buf] = readQuiet(s, buf, 0.3);
    fprintf("%s\n", strjoin(pr(contains(pr, "speed")), newline));
end

%% Measure the rails (direct switches), unless calRails = false
cal = struct("rail", {}, "psi", {});
if calRails
    if calN < 2 || calHoldMs < 100 || calHoldMs > 10000 || calAvgMs >= calHoldMs
        error("need calN >= 2, calHoldMs 100..10000 and calAvgMs < calHoldMs");
    end
    try
        [~, buf] = sendSettings(s, buf, "set p_post " + calHoldMs);
        writeline(s, "status"); [st, buf] = readQuiet(s, buf, 0.5);
        r = "a"; if any(contains(st, "PRV rail A ")), r = "b"; end   % first move must change rail
        for k = 1:calN
            if k > 1, if r == "a", r = "b"; else, r = "a"; end, end
            writeline(s, "direct " + r);
            [rk, ck, buf] = collectRun(s, buf, 60);
            [Pk, ~] = parseRun(rk, ck);
            m = Pk.t_s >= Pk.t_s(end) - calAvgMs / 1000;
            cal(end+1) = struct("rail", r, "psi", mean(Pk.chamber_psi(m))); %#ok<SAGROW>
            fprintf("  rail %s: %.1f psi\n", upper(r), cal(end).psi);
        end
        [~, buf] = sendSettings(s, buf, "set p_post " + T.p_post);
    catch calErr
        try, writeline(s, "stop"); pause(0.3); catch, end
        rethrow(calErr);
    end
    ra = [cal([cal.rail] == "a").psi]; rb = [cal([cal.rail] == "b").psi];
    A.rail_a_psi = round(mean(ra)); A.rail_b_psi = round(mean(rb));
    fprintf("Rails measured: A = %d psi (%s), B = %d psi (%s)\n", A.rail_a_psi, ...
            strjoin(compose("%.0f", ra), ", "), A.rail_b_psi, strjoin(compose("%.0f", rb), ", "));
    if abs(A.rail_a_psi - A.rail_b_psi) < 3 * A.eq_band
        warning("The two rails are only %d psi apart: check the rail supplies.", abs(A.rail_a_psi - A.rail_b_psi));
    end
    [~, buf] = sendSettings(s, buf, ["set rail_a_psi " + max(0, A.rail_a_psi); "set rail_b_psi " + max(0, A.rail_b_psi)]);
end

%% Run everything first (soft run, then the direct switches); save and plot after.
% On any error: send "stop" so no coil stays on, save what was collected, then show the error.
raw = strings(0,1); csv = strings(0,1);                  % soft run
Dk = struct("cmd", {}, "tSend", {}, "raw", {}, "csv", {}); % one entry per direct command
rTail = strings(0,1); runErr = [];
try
    writeline(s, runCmd);
    [raw, csv, buf] = collectRun(s, buf, maxWait);

    if nDirect > 0
        % Log each direct switch for 'dwell' after it (p_post), so the gap between
        % switches is the dwell plus the time to send the data (a fraction of a second).
        [~, buf] = sendSettings(s, buf, "set p_post " + T.dwell);
        rails = strings(1, nDirect + 1); rails(1) = startRail;
        for k = 2:nDirect + 1, rails(k) = "a"; if rails(k-1) == "a", rails(k) = "b"; end, end
        tHost = tic;
        for k = 1:nDirect + 1                       % k = 1 only puts the PRV on the start rail
            cmd = "direct " + rails(k);
            tSend = toc(tHost);
            writeline(s, cmd);
            [rk, ck, buf] = collectRun(s, buf, 60);
            if any(startsWith(rk, "Already on rail")), ck = strings(0,1); end
            Dk(end+1) = struct("cmd", cmd, "tSend", tSend, "raw", rk, "csv", ck); %#ok<SAGROW>
            fprintf("  direct %d/%d done (%s)\n", k - 1, nDirect, cmd);
        end
        writeline(s, "rail off"); [r1, buf] = readQuiet(s, buf, 0.5);      % PRV centre
        writeline(s, "pololu off"); [r2, buf] = readQuiet(s, buf, 0.5);    % all bypass coils off
        [~, buf] = sendSettings(s, buf, "set p_post " + T.p_post);
        rTail = [r1(:); r2(:)];
    end
catch runErr
    try, writeline(s, "stop"); pause(0.3); catch, end
    fprintf(2, 'Stopped: sent "stop" to the Pico (all coils off, Maxon disabled). Saving what was collected.\n');
end

%% Save and plot: soft run -> <time>_<runCmd>.*
if ~isempty(raw)
    base = fullfile(outDir, stamp + "_" + regexprep(runCmd, "\W+", "_") + "_auto");
    fid = fopen(base + "_raw.txt", "w"); fprintf(fid, "%s\n", [string(statusTxt(:)); raw(:)]); fclose(fid);
    [P, E] = parseRun(raw, csv);
    writetable(P, base + "_data.csv");
    writetable(E, base + "_coil_events.csv");
    info = struct("port",port,"runCmd",runCmd,"setup",setup,"timing",T,"p_hz",pHz,"status",statusTxt, ...
                  "raw",raw,"date",datetime("now"),"maxonRpm",maxonRpm,"auto",A,"cal",cal, ...
                  "eq",raw(contains(raw, " EQ ")));
    eqLines = raw(contains(raw, " EQ "));
    fprintf("SSV centring: %d by pressure, %d by the motor-time backstop\n", ...
            sum(contains(eqLines, "trigger")), sum(contains(eqLines, "backstop")));
    save(base + ".mat", "P", "E", "info");
    fprintf("Saved %d data samples and %d coil events to\n  %s.*\n", height(P), height(E), base);
    plotRun(P, E, runCmd);
end

%% Save and plot: direct switches -> <time>_directs_<rail>_<n>.*
if ~isempty(Dk)
    rawD = strings(0,1); PD = table(); ED = table();
    for k = 1:numel(Dk)
        rawD = [rawD; "## " + Dk(k).cmd + sprintf(" (sent at %.3f s)", Dk(k).tSend); Dk(k).raw(:)]; %#ok<AGROW>
        [Pk, Ek] = parseRun(Dk(k).raw, Dk(k).csv);
        Pk.t_s = Pk.t_s + Dk(k).tSend; Ek.t_s = Ek.t_s + Dk(k).tSend;   % one time axis (PC clock)
        Pk.switch_no = repmat(k - 1, height(Pk), 1);                    % 0 = move to the start rail
        Ek.switch_no = repmat(k - 1, height(Ek), 1);
        PD = [PD; Pk]; ED = [ED; Ek]; %#ok<AGROW>
    end
    rawD = [rawD; rTail];
    baseD = fullfile(outDir, stamp + "_directs_" + startRail + "_" + nDirect);
    fid = fopen(baseD + "_raw.txt", "w"); fprintf(fid, "%s\n", rawD); fclose(fid);
    P = PD; E = ED;
    writetable(P, baseD + "_data.csv");
    writetable(E, baseD + "_coil_events.csv");
    info = struct("port",port,"runCmd","direct x" + nDirect,"timing",T,"p_hz",pHz,"maxonRpm",maxonRpm, ...
                  "status",statusTxt,"raw",rawD,"date",datetime("now"), ...
                  "note","t_s is PC time from the first direct command; each switch is its own Pico sequence");
    save(baseD + ".mat", "P", "E", "info");
    fprintf("Saved %d data samples and %d coil events to\n  %s.*\n", height(P), height(E), baseD);
    plotRun(P, E, (numel(Dk) - 1) + " direct switches from rail " + startRail);
end
if isempty(runErr) && string(maxonAfter) == "off" && maxonRpm ~= "off"
    writeline(s, "maxon off"); [~, buf] = readQuiet(s, buf, 0.3);
    fprintf("Maxon disabled (coasting).\n");
end
if ~isempty(runErr), rethrow(runErr); end

%% helpers
% Send "set ..." commands; stop if the Pico refuses one.
function [rep, buf] = sendSettings(s, buf, cmds)
rep = strings(0,1);
for c = cmds(:)'
    writeline(s, c); [r, buf] = readQuiet(s, buf, 0.3);
    bad = r(contains(r, ["must be", "Unknown", "Busy", "first"]));
    if ~isempty(bad), error("Pico refused ""%s"": %s", c, bad(1)); end
    rep = [rep; r]; %#ok<AGROW>
end
end

% Read one sequence: coil log, then the CSV block.
function [raw, csv, buf] = collectRun(s, buf, maxWait)
raw = strings(0,1); csv = strings(0,1); inCSV = false; csvDone = false;
tEnd = NaN; t0 = tic; lastRx = tic; lastMsg = tic;
while toc(t0) < maxWait
    [lns, buf] = pullLines(s, buf);
    if isempty(lns)
        % finished, and nothing received for 5 s: no (more) CSV is coming
        if ~isnan(tEnd) && toc(lastRx) > 5, break; end
        pause(0.01); continue
    end
    lastRx = tic;
    if toc(lastMsg) > 5
        fprintf("  %.0f s: %d data lines received\n", toc(t0), numel(csv)); lastMsg = tic;
    end
    for ln = lns'
    raw(end+1,1) = ln; %#ok<AGROW>
    if startsWith(ln, ["Busy", "Unknown"]), error("Pico: %s", ln); end
    if startsWith(ln, "Already on rail"), tEnd = -Inf; csvDone = true; end
    if startsWith(ln, "State:"), tEnd = toc(t0); end
    if startsWith(ln, "CSV_BEGIN"), inCSV = true; continue, end
    if startsWith(ln, "CSV_END"), csvDone = true; inCSV = false; continue, end
    if inCSV && ~startsWith(ln, "t_us"), csv(end+1,1) = ln; end %#ok<AGROW>
    end
    if csvDone, break, end
end
if ~csvDone
    warning("Incomplete: %d data lines received after %.0f s. Last lines from the Pico:\n%s", ...
            numel(csv), toc(t0), strjoin(raw(max(1,end-9):end), newline));
end
end

% CSV lines -> P (t_s, chamber_psi, speed_rpm, torque_nm); coil lines -> E.
function [P, E] = parseRun(raw, csv)
if isempty(csv), v = zeros(0,4); else, v = double(split(csv(:), ",")); end
if numel(csv) == 1, v = v.'; end
P = table(v(:,1)/1e6, v(:,2), v(:,3), v(:,4), ...
          'VariableNames', ["t_s","chamber_psi","speed_rpm","torque_nm"]);
% Coil log lines:  "#3  t =    2550000 us  SSV_a  ON"  or  "t = ... us  PRV_a  off"
% (\d*) always takes part in the match, so every hit gives exactly 4 tokens.
tok = regexp(raw, "^#?(\d*)\s*t =\s*(-?\d+) us\s+(\S+)\s+(ON|off)$", "tokens", "once");
tok = tok(~cellfun(@isempty, tok));
tok = reshape(string(vertcat(tok{:})), [], 4);
sw = double(tok(:,1)); sw(isnan(sw)) = 0;
E = table(double(tok(:,2))/1e6, sw, tok(:,3), tok(:,4) == "ON", ...
          'VariableNames', ["t_s","switch_no","coil","on"]);
end

function plotRun(P, E, name)
figure("Name", name);
on = E(E.on, :);
cols = struct("PRV_a","k","PRV_b","k","SSV_a","b","SSV_b","b","BYP","r","BYP_M1","r","BYP_M2","m");
ys = ["chamber_psi","speed_rpm","torque_nm"]; yl = ["Chamber (psi)","Speed (rpm)","Torque (N m)"];
ax = gobjects(3,1);
for q = 1:3
    ax(q) = subplot(3,1,q); hold on; grid on
    plot(P.t_s, P.(ys(q)), ".-", "MarkerSize", 2);
    for k = 1:height(on)
        xline(on.t_s(k), "--", "Color", cols.(char(on.coil(k))), "HandleVisibility", "off");
    end
    ylabel(yl(q));
end
xlabel("Time (s)"); linkaxes(ax, "x");
title(ax(1), name + " (dashed: coil ON; black PRV, blue SSV, red/magenta bypass)")
end

% Split everything received so far into complete lines; keep the partial rest in buf.
function [lines, buf] = pullLines(s, buf)
n = s.NumBytesAvailable;
if n > 0, buf = buf + string(read(s, n, "char")); end
parts = split(buf, newline);
buf = parts(end);
lines = regexprep(strtrim(parts(1:end-1)), "^(>\s*)+", "");
lines = lines(strlength(lines) > 0);
end

% Collect lines until the port has been quiet for `quiet` seconds.
function [lines, buf] = readQuiet(s, buf, quiet)
lines = strings(0,1); last = tic;
while toc(last) < quiet
    [l, buf] = pullLines(s, buf);
    if ~isempty(l), lines = [lines; l]; last = tic; else, pause(0.02); end %#ok<AGROW>
end
end
