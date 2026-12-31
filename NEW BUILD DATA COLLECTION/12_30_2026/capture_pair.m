%% capture_pair.m - chamber run, then (after you move the sensor) the same run on the rail
% Needs the 2026-12-28 firmware (ssv_auto), on the Pico W or the Pico 2.
% Close the VS Code serial monitor first.
%
% 1. CHAMBER RUN: the GP26 Trafag on the chamber. Measures the rails with a few direct
%    switches, then runs runCmd with ssv_auto on (the SSV centres when the chamber
%    reaches the new rail), exactly like capture_run_auto.m.
% 2. Coils off, Maxon off, and the script WAITS: move the sensor to the rail (see the
%    safety steps it prints), then press Enter.
% 3. RAIL RUN: ssv_auto off. Each switch keeps the SSV open exactly as long as the same
%    switch did in the chamber run. The firmware has one 'motor' value, so the switches
%    are sent one at a time ("set motor ..." then "switch b", "switch a", ...). The Pico
%    and the port stay as they are in between (settings and zeros are kept).
%    The pause between switches is longer than dwell (the data is sent in between), so
%    the recordings are laid on the chamber run's time axis: every switch starts at the
%    same time as in the chamber run.
% 4. Saves data/<time>_cycle_a_10_auto_A<psi>_B<psi>psi_<rpm>rpm.* (chamber, column chamber_psi)
%    and data/<time>_cycle_a_10_rail_A<psi>_B<psi>psi_<rpm>rpm.* (rail, column rail_psi), with
%    the two rails measured before the chamber run in the names and in info.rail_a_psi /
%    rail_b_psi (the rail file also has what the rail sensor read). <rpm> is the measured
%    speed averaged over that run's data, not the command (info.speed_avg_rpm; the command
%    is in info.maxonRpm). Then draws both with
%    plot_two_runs.m (pressure, speed, torque, torque from pressure).

%% Settings
port        = "COM7";              % Pico W
runCmd      = "cycle a 10";        % cycle a|b n
pHz         = 1000;
logCapacity = 20000;               % Pico W (Pico 2: 32000)
maxonRpm    = 1000;               % e.g. 600, or "off"
maxonSettle = 3;                   % s
maxonLimit  = 1924;
outDir      = fullfile(fileparts(mfilename("fullpath")), "data");

% T = struct();
% T.byp_lead   = 50;     % ms   bypass closed -> SSV shift
% T.ssv_to_prv = 50;     % ms   SSV shift -> PRV switch
% T.prv_dead   = 0;      % ms
% T.motor      = 2000;   % ms   chamber run: longest the SSV may stay shifted (backstop)
% T.byp_gap    = 0;      % ms
% T.dwell      = 500;    % ms   bypass open -> next switch
% T.pullin     = 200;    % ms
% T.prv_boost  = 100;    % ms
% T.fast_off   = 0;      % ms
% T.p_post     = 500;    % ms
% T.event_us   = 100;    % us

T = struct();
T.byp_lead   = 50;     % ms   bypass closed -> first valve (the PRV when ssv_to_prv is negative)
T.ssv_to_prv = -40;    % ms   SSV shift -> PRV switch (negative: PRV first)
T.prv_dead   = 0;      % ms
T.motor      = 1000;   % ms   was 2000: backstop only, so the log fits at 1000 Hz
T.byp_gap    = 0;      % ms
T.dwell      = 500;    % ms   bypass open -> next switch
T.pullin     = 200;    % ms
T.prv_boost  = 100;    % ms
T.fast_off   = 0;      % ms
T.p_post     = 500;    % ms
T.event_us   = 100;    % us

A = struct();
A.ssv_auto   = 1;
A.eq_band    = 30;     % psi
A.eq_lead    = 50;     % ms
A.eq_min     = 60;    % ms   was 130: the chamber fills faster at 800 rpm
calN         = 4;      % direct switches to measure the rails
calHoldMs    = 1500;
calAvgMs     = 500;

%% Checks
maxonRpm = string(maxonRpm);
if maxonRpm ~= "off"
    r = str2double(maxonRpm);
    if isnan(r) || r ~= round(r) || abs(r) > maxonLimit
        error("maxonRpm must be ""off"" or a whole number from -%d to %d", maxonLimit, maxonLimit);
    end
end
tok = regexp(runCmd, "^\s*cycle\s+([ab])\s*(\d*)\s*$", "tokens", "once");
if isempty(tok), error("runCmd must be ""cycle a|b n"""); end
startRail = string(tok{1}); nSw = str2double(tok{2}); if isnan(nSw), nSw = 10; end
tRun = T.dwell + nSw * (T.byp_lead + abs(T.ssv_to_prv) + T.prv_dead + T.motor + T.byp_gap + T.dwell);
tLog = (tRun + T.p_post) / 1000;
if tLog * pHz > logCapacity
    pHz = max(10, floor(logCapacity / tLog / 10) * 10);
    fprintf("The chamber run could last %.1f s: logging at %d Hz so it fits.\n", tLog, pHz);
end
setup = ["set p_hz " + pHz; "set p_log 1"];
for f = string(fieldnames(T))', setup(end+1) = "set " + f + " " + T.(f); end %#ok<SAGROW>
for f = string(fieldnames(A))', setup(end+1) = "set " + f + " " + A.(f); end %#ok<SAGROW>
other = @(r) string(setdiff(["a" "b"], r));

%% Open port
clear cleanup s
s = serialport(port, 115200, "Timeout", 0.2);
configureTerminator(s, "LF");
setDTR(s, true);
cleanup = onCleanup(@() delete(s));
pause(2); flush(s);
buf = "";
[~, buf] = sendSettings(s, buf, setup);
writeline(s, "status"); [statusTxt, buf] = readQuiet(s, buf, 0.5);
if ~any(contains(statusTxt, "PRV rail")), error("No reply to ""status"" on %s", port); end
if ~isfolder(outDir), mkdir(outDir); end

%% 1. Chamber run
stamp1 = string(datetime("now","Format","yyyyMMdd_HHmmss"));
cal = struct("rail", {}, "psi", {});
raw1 = strings(0,1); csv1 = strings(0,1);
try
    writeline(s, "maxon off"); [~, buf] = readQuiet(s, buf, 0.3);
    [~, buf] = sendSettings(s, buf, "set p_post " + calHoldMs);
    writeline(s, "status"); [st, buf] = readQuiet(s, buf, 0.5);
    r = "a"; if any(contains(st, "PRV rail A ")), r = "b"; end
    for k = 1:calN
        if k > 1, r = other(r); end
        writeline(s, "direct " + r);
        [rk, ck, buf] = collectRun(s, buf, 60);
        [Pk, ~] = parseRun(rk, ck);
        m = Pk.t_s >= Pk.t_s(end) - calAvgMs / 1000;
        cal(end+1) = struct("rail", r, "psi", mean(Pk.chamber_psi(m))); %#ok<SAGROW>
    end
    A.rail_a_psi = round(mean([cal([cal.rail] == "a").psi]));
    A.rail_b_psi = round(mean([cal([cal.rail] == "b").psi]));
    fprintf("Rails: A = %d psi, B = %d psi\n", A.rail_a_psi, A.rail_b_psi);
    [~, buf] = sendSettings(s, buf, ["set p_post " + T.p_post; ...
        "set rail_a_psi " + max(0, A.rail_a_psi); "set rail_b_psi " + max(0, A.rail_b_psi)]);
    buf = setMaxon(s, buf, maxonRpm, maxonSettle);
    fprintf("Chamber run: %s ...\n", runCmd);
    writeline(s, runCmd);
    [raw1, csv1, buf] = collectRun(s, buf, tLog + 120);
catch err
    try, writeline(s, "stop"); pause(0.3); catch, end
    rethrow(err);
end
writeline(s, "maxon off"); [~, buf] = readQuiet(s, buf, 0.3);
[P, E] = parseRun(raw1, csv1);
if height(P) == 0 || height(E) == 0, error("The chamber run returned no data"); end
eqLines = raw1(contains(raw1, " EQ "));
fprintf("SSV centring: %d by pressure, %d by the motor-time backstop\n", ...
        sum(contains(eqLines, "trigger")), sum(contains(eqLines, "backstop")));
railTag = sprintf("_A%d_B%dpsi", A.rail_a_psi, A.rail_b_psi);   % rails in the file names
speedAvg1 = mean(P.speed_rpm, "omitnan");                       % measured speed, whole chamber run
fprintf("Chamber run: measured speed %.1f rpm on average (command: %s)\n", speedAvg1, maxonRpm);
base1 = fullfile(outDir, stamp1 + "_" + regexprep(runCmd, "\W+", "_") + "_auto" + railTag + sprintf("_%.0frpm", speedAvg1));
fid = fopen(base1 + "_raw.txt", "w"); fprintf(fid, "%s\n", [statusTxt(:); raw1(:)]); fclose(fid);
writetable(P, base1 + "_data.csv"); writetable(E, base1 + "_coil_events.csv");
info = struct("port",port,"runCmd",runCmd,"rail_a_psi",A.rail_a_psi,"rail_b_psi",A.rail_b_psi, ...
              "timing",T,"auto",A,"cal",cal,"p_hz",pHz, ...
              "maxonRpm",maxonRpm,"speed_avg_rpm",speedAvg1,"pressure_sensor","chamber","status",statusTxt, ...
              "raw",raw1,"eq",eqLines,"date",datetime("now"));
save(base1 + ".mat", "P", "E", "info");
fprintf("Saved the chamber run to %s.*\n", base1);
P1 = P; E1 = E;

% SSV times and switch starts of the chamber run, per switch
coil = string(E1.coil);
motorMs = nan(1, nSw); tStart1 = nan(1, nSw);
for n = 1:nSw
    e = E1.switch_no == n;
    iOn  = find(e & E1.on  & startsWith(coil, "SSV"), 1);
    iOff = find(e & ~E1.on & startsWith(coil, "SSV"), 1);
    iPrv = find(e & E1.on  & startsWith(coil, "PRV"), 1);
    if isempty(iOn) || isempty(iOff) || isempty(iPrv), continue, end
    motorMs(n) = max(0, round(1000 * (E1.t_s(iOff) - max(E1.t_s(iOn), E1.t_s(iPrv)))));
    tStart1(n) = min(E1.t_s(e));                         % bypass closes
end
if any(isnan(motorMs)), error("Switches %s are missing in the chamber run's coil log", mat2str(find(isnan(motorMs)))); end
fprintf("Motor times for the rail run (ms): %s\n", strjoin(string(motorMs), " "));

%% 2. Move the sensor
fprintf(['\n================================================================\n' ...
         ' All coils are off and the Maxon is disabled.\n' ...
         ' With all coils off the bypass is CLOSED: the chamber can still hold pressure.\n' ...
         ' Before you loosen the sensor:\n' ...
         '   1. Shut off the pressure supply.\n' ...
         '   2. Relieve the pressure in the line you are opening, and in the chamber.\n' ...
         '   3. Check that the gauge reads zero.\n' ...
         ' Move the Trafag from the CHAMBER to the RAIL (same GP26 input), tighten it,\n' ...
         ' turn the supply back on and let the rails come up.\n' ...
         '================================================================\n']);
input(' Press Enter for the rail run (Ctrl+C to stop here) ', 's');
flush(s); buf = "";
writeline(s, "p"); [pr, buf] = readQuiet(s, buf, 0.3);
fprintf("%s\n", strjoin(pr(contains(pr, "psi")), " "));

%% 3. Rail run
stamp2 = string(datetime("now","Format","yyyyMMdd_HHmmss"));
P2 = table(); E2 = table(); raw2 = strings(0,1); runErr = [];
try
    [~, buf] = sendSettings(s, buf, ["set ssv_auto 0"; "set p_post " + T.dwell]);
    writeline(s, "direct " + startRail); [rk, ~, buf] = collectRun(s, buf, 60);   % as the cycle's first move
    raw2 = [raw2; rk(:)];
    buf = setMaxon(s, buf, maxonRpm, maxonSettle);
    onRail = startRail;
    for n = 1:nSw
        r = other(onRail);
        [~, buf] = sendSettings(s, buf, "set motor " + motorMs(n));
        writeline(s, "switch " + r);
        [rk, ck, buf] = collectRun(s, buf, 60);
        raw2 = [raw2; "## switch " + n + " to " + r + ", motor " + motorMs(n) + " ms"; rk(:)]; %#ok<AGROW>
        [Pk, Ek] = parseRun(rk, ck);
        if height(Pk) == 0 || height(Ek) == 0, error("No data from switch %d", n); end
        off = tStart1(n) - min(Ek.t_s);                  % same start time as in the chamber run
        Pk.t_s = Pk.t_s + off;  Ek.t_s = Ek.t_s + off;  Ek.switch_no(:) = n;
        if n < nSw, Pk = Pk(Pk.t_s < tStart1(n + 1), :); end   % no overlap with the next switch
        if n > 1,   Pk = Pk(Pk.t_s >= tStart1(n), :); end      % no overlap with the previous switch
        P2 = [P2; Pk]; E2 = [E2; Ek]; %#ok<AGROW>
        onRail = r;
        fprintf("  switch %d/%d done\n", n, nSw);
    end
catch runErr
    fprintf(2, 'Rail run stopped: %s\n', runErr.message);
end
try, writeline(s, "stop"); pause(0.3); catch, end           % all coils off, Maxon disabled
try, [~, buf] = sendSettings(s, buf, ["set motor " + T.motor; "set ssv_auto " + A.ssv_auto]); catch, end

%% 4. Save the rail run and plot both
if height(P2) > 0
    P2 = renamevars(P2, "chamber_psi", "rail_psi");
    P = P2; E = E2;
    % rails as the rail sensor read them: last 100 ms before each switch starts
    rr = nan(1, nSw);
    for n = 1:nSw
        m = P.t_s >= tStart1(n) - 0.1 & P.t_s < tStart1(n);
        if any(m), rr(n) = mean(P.rail_psi(m)); end
    end
    onA = mod((1:nSw) - 1, 2) == 0;  if startRail == "b", onA = ~onA; end   % rail before switch n
    railMeas = [mean(rr(onA), "omitnan"), mean(rr(~onA), "omitnan")];
    fprintf("Rail sensor before the switches: A = %.0f psi, B = %.0f psi (chamber run: A = %d, B = %d)\n", ...
            railMeas, A.rail_a_psi, A.rail_b_psi);
    speedAvg2 = mean(P.speed_rpm, "omitnan");                   % measured speed, whole rail run
    fprintf("Rail run: measured speed %.1f rpm on average (command: %s)\n", speedAvg2, maxonRpm);
    base2 = fullfile(outDir, stamp2 + "_" + regexprep(runCmd, "\W+", "_") + "_rail" + railTag + sprintf("_%.0frpm", speedAvg2));
    fid = fopen(base2 + "_raw.txt", "w"); fprintf(fid, "%s\n", raw2); fclose(fid);
    writetable(P, base2 + "_data.csv"); writetable(E, base2 + "_coil_events.csv");
    info = struct("port",port,"runCmd",runCmd,"rail_a_psi",A.rail_a_psi,"rail_b_psi",A.rail_b_psi, ...
                  "rail_a_psi_railsensor",railMeas(1),"rail_b_psi_railsensor",railMeas(2), ...
                  "timing",T,"p_hz",pHz,"maxonRpm",maxonRpm,"speed_avg_rpm",speedAvg2,"pressure_sensor","rail","refFile",base1 + ".mat","motorMs",motorMs, ...
                  "raw",raw2,"date",datetime("now"), ...
                  "note","single switches, each moved to the chamber run's switch start time");
    save(base2 + ".mat", "P", "E", "info");
    fprintf("Saved the rail run to %s.*\n", base2);
    pairRuns   = {char(base1 + ".mat"), char(base2 + ".mat")};
    pairLabels = {'Chamber pressure', 'Rail pressure'};
    plot_two_runs
end
if ~isempty(runErr), rethrow(runErr); end

%% helpers
function buf = setMaxon(s, buf, rpm, settle)
writeline(s, "maxon " + rpm); [mr, buf] = readQuiet(s, buf, 0.3);
if any(contains(mr, "Direction change"))
    writeline(s, "maxon 0"); [~, buf] = readQuiet(s, buf, 1.0);
    writeline(s, "maxon " + rpm); [mr, buf] = readQuiet(s, buf, 0.3);
end
if any(contains(mr, ["maxon needs", "Direction change", "Unknown", "Busy"]))
    error("Pico refused ""maxon %s"": %s", rpm, strjoin(mr, " | "));
end
if rpm ~= "off" && settle > 0
    pause(settle);
    writeline(s, "p"); [pr, buf] = readQuiet(s, buf, 0.3);
    fprintf("Maxon %s: %s\n", rpm, strjoin(pr(contains(pr, "speed")), " "));
end
end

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