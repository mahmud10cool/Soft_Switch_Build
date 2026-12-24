%% capture_run.m - run a sequence on the valve-control Pico and save the data
% Close the VS Code serial monitor first (only one program can hold the port).
% TEMPORARY control + DAQ firmware (pico_valve_control_today): logs chamber pressure,
% Maxon speed and current. Saves data/<time>_<cmd>_raw.txt, _data.csv, _coil_events.csv
% and .mat, then plots. runCmd can also be "rec 5000" (log 5 s, no valve moves).

%% Settings
port     = "COM6";                 % Pico's port (Device Manager / serialportlist)
runCmd   = "cycle a 10";           % switch a|b, direct a|b, cycle a|b [n] or rec <ms>
pHz      = 1000;                   % Hz, logging rate (lowered automatically if the run won't fit)
maxWait  = 300;                    % s, give up after this long
outDir   = fullfile(fileparts(mfilename("fullpath")), "data");
extra    = "";                     % any other commands to send first, e.g. ["set hold 100"]

% Timing (all sent with "set" before every run; limits are the firmware's).
% One soft switch: bypass closed -> byp_lead -> SSV shift -> ssv_to_prv -> PRV
%   -> motor -> SSV centre -> byp_gap -> bypass open -> dwell -> next switch
T = struct();
T.byp_lead   = 100;    % ms   0..5000     bypass closed -> SSV shift
T.ssv_to_prv = 100;    % ms  -5000..60000 SSV shift -> PRV switch (negative: PRV first)
T.prv_dead   = 0;      % ms   0..5000     old PRV coil off -> new PRV coil on
T.motor      = 250;   % ms   0..600000   SSV+PRV switched -> SSV centre
T.byp_gap    = 0;      % ms   0..5000     SSV centre -> bypass open
T.dwell      = 1000;   % ms   10..600000  cycle: bypass open -> next switch
T.pullin     = 200;    % ms   0..10000    SSV/bypass full voltage before hold
T.prv_boost  = 100;    % ms   0..300      PRV switch-on boost
T.fast_off   = 0;      % ms   0..20       reverse pulse at coil switch-off (0 = off)
T.p_post     = 500;    % ms   0..10000    keep logging after the sequence ends
T.event_us   = 100;    % us   1..10000    EVENT pulse width

lim = struct("byp_lead",[0 5000], "ssv_to_prv",[-5000 60000], "prv_dead",[0 5000], ...
    "motor",[0 600000], "byp_gap",[0 5000], "dwell",[10 600000], "pullin",[0 10000], ...
    "prv_boost",[0 300], "fast_off",[0 20], "p_post",[0 10000], "event_us",[1 10000]);
logCapacity = 32000;               % samples the Pico can hold (D_LOG_MAX_SAMPLES)

%% Check the timing and that the log will hold the whole run
for f = string(fieldnames(T))'
    v = T.(f);
    if v ~= round(v) || v < lim.(f)(1) || v > lim.(f)(2)
        error("%s = %g is outside %d..%d (whole numbers only)", f, v, lim.(f)(1), lim.(f)(2));
    end
end
tSwitch = T.byp_lead + abs(T.ssv_to_prv) + T.prv_dead + T.motor + T.byp_gap;   % ms
tok = string(regexp(runCmd, "^\s*(\w+)\s*([ab])?\s*(\d*)", "tokens", "once"));   % [cmd rail number]
if isempty(tok), tok = ["" "" ""]; end
num = str2double(tok(end));                            % NaN if no number given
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

send = @(c) writeline(s, c);
buf = "";
for c = setup', send(c); [rep, buf] = readQuiet(s, buf, 0.3);
    bad = rep(contains(rep, ["must be", "Unknown", "Busy", "first"]));
    if ~isempty(bad), error("Pico refused ""%s"": %s", c, bad(1)); end
end
send("status"); [statusTxt, buf] = readQuiet(s, buf, 0.5);
if ~any(contains(statusTxt, "PRV rail"))
    error("No reply to ""status"" on %s. Wrong port, or the new firmware isn't flashed?", port);
end

%% Run and collect
send(runCmd);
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
    raw(end+1) = ln; %#ok<SAGROW>
    if startsWith(ln, ["Busy", "Unknown"]), error("Pico: %s", ln); end
    if startsWith(ln, "State:"), tEnd = toc(t0); end
    if startsWith(ln, "CSV_BEGIN"), inCSV = true; csvHeader = ln; continue, end
    if startsWith(ln, "CSV_END"), csvDone = true; inCSV = false; continue, end
    if inCSV && ~startsWith(ln, "t_us"), csv(end+1) = ln; end %#ok<SAGROW>
    end
    if csvDone, break, end
end
if ~csvDone
    warning("Incomplete: %d data lines received after %.0f s. Last lines from the Pico:\n%s", ...
            numel(csv), toc(t0), strjoin(raw(max(1,end-9):end), newline));
end

%% Save the raw serial text first, so nothing is lost if parsing fails
if ~isfolder(outDir), mkdir(outDir); end
base = fullfile(outDir, string(datetime("now","Format","yyyyMMdd_HHmmss")) + "_" + ...
                regexprep(runCmd, "\W+", "_"));
fid = fopen(base + "_raw.txt", "w"); fprintf(fid, "%s\n", [string(statusTxt(:)); string(raw(:))]); fclose(fid);

%% Parse
% Data: t_us,chamber_psi,speed_rpm,current_a
if isempty(csv), v = zeros(0,4); else, v = double(split(csv(:), ",")); end
if numel(csv) == 1, v = v.'; end
P = table(v(:,1)/1e6, v(:,2), v(:,3), v(:,4), ...
          'VariableNames', ["t_s","chamber_psi","speed_rpm","current_a"]);

% Coil log lines:  "#3  t =    2550000 us  SSV_a  ON"  or  "t = ... us  PRV_a  off"
% (\d*) always takes part in the match, so every hit gives exactly 4 tokens.
tok = regexp(raw, "^#?(\d*)\s*t =\s*(-?\d+) us\s+(\S+)\s+(ON|off)$", "tokens", "once");
tok = tok(~cellfun(@isempty, tok));
tok = reshape(string(vertcat(tok{:})), [], 4);
sw = double(tok(:,1)); sw(isnan(sw)) = 0;
E = table(double(tok(:,2))/1e6, sw, tok(:,3), tok(:,4) == "ON", ...
          'VariableNames', ["t_s","switch_no","coil","on"]);

%% Save
writetable(P, base + "_data.csv");
writetable(E, base + "_coil_events.csv");
info = struct("port",port,"runCmd",runCmd,"setup",setup,"timing",T,"p_hz",pHz,"status",statusTxt, ...
              "raw",raw,"date",datetime("now"));
save(base + ".mat", "P", "E", "info");
fprintf("Saved %d data samples and %d coil events to\n  %s.*\n", height(P), height(E), base);

%% Plot
figure("Name", runCmd);
on = E(E.on, :);
cols = struct("PRV_a","k","PRV_b","k","SSV_a","b","SSV_b","b","BYP","r","BYP_M1","r","BYP_M2","m");
ys = ["chamber_psi","speed_rpm","current_a"]; yl = ["Chamber (psi)","Speed (rpm)","Current (A)"];
ax = gobjects(3,1);
for q = 1:3
    ax(q) = subplot(3,1,q); hold on; grid on
    plot(P.t_s, P.(ys(q)));
    for k = 1:height(on)
        xline(on.t_s(k), "--", "Color", cols.(char(on.coil(k))), "HandleVisibility", "off");
    end
    ylabel(yl(q));
end
xlabel("Time from SYNC (s)"); linkaxes(ax, "x");
title(ax(1), runCmd + " (dashed: coil ON; black PRV, blue SSV, red/magenta bypass)")

%% helpers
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
