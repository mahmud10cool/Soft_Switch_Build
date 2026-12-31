%% capture_sweep.m - soft-switch cycles at several Maxon speeds, then one overlay plot
% Needs the 2026-12-28 firmware (ssv_auto). Close the VS Code serial monitor first.
% 1. Measures the two rails with a few direct switches (Maxon off), as capture_run_auto.m.
% 2. For each entry of 'speeds': sets the Maxon, waits maxonSettle, runs runCmd with the
%    SSV centred by pressure (ssv_auto), and keeps the data.
% 3. Maxon off, saves everything to data/<time>_sweep.mat (+ _raw.txt), then calls
%    plot_sweep.m: one up and one down switch per speed, overlaid, and the transition
%    times against speed. Re-plot later with plot_sweep (newest) or plot_sweep(file).
% On any error: "stop" (all coils off, Maxon off), and whatever was collected is saved.

%% Settings
port        = "COM6";
speeds      = ["off", 300:100:1000];   % rpm; "off" = Maxon disabled (baseline)
runCmd      = "cycle a 10";        % 10 switches = 5 up-and-down pairs at each speed
pHz         = 1000;                % Hz logging (lowered automatically if a run won't fit)
maxonSettle = 3;                   % s at each new speed before the run
maxonLimit  = 1924;                % rpm the firmware accepts
outDir      = fullfile(fileparts(mfilename("fullpath")), "data");

T = struct();                      % timing, as in capture_run_auto.m
T.byp_lead   = 50;     % ms   bypass closed -> SSV shift
T.ssv_to_prv = 50;     % ms   SSV shift -> PRV switch
T.prv_dead   = 0;      % ms
T.motor      = 1000;   % ms   longest the SSV may stay shifted (backstop)
T.byp_gap    = 0;      % ms
T.dwell      = 500;    % ms   bypass open -> next switch
T.pullin     = 200;    % ms
T.prv_boost  = 100;    % ms
T.fast_off   = 0;      % ms
T.p_post     = 500;    % ms
T.event_us   = 100;    % us

A = struct();                      % pressure-triggered SSV centring
A.ssv_auto   = 1;
A.eq_band    = 30;     % psi  centre when this close to the rail psi
A.eq_lead    = 50;     % ms   centre this much early, from the pressure slope
A.eq_min     = 130;    % ms   start watching after SSV + PRV switched (PRV needs ~120 ms)
calN         = 4;      % direct switches to measure the rails (Maxon off)
calHoldMs    = 1500;   % ms recorded after each
calAvgMs     = 500;    % ms at the end that are averaged
logCapacity  = 32000;  % samples the Pico holds

%% Checks
speeds = string(speeds);
for v = speeds(speeds ~= "off")
    r = str2double(v);
    if isnan(r) || r ~= round(r) || abs(r) > maxonLimit
        error("speeds: ""%s"" must be ""off"" or a whole number from -%d to %d", v, maxonLimit, maxonLimit);
    end
end
n = str2double(regexp(runCmd, "\d+$", "match", "once")); if isnan(n), n = 10; end
tRun = T.dwell + n * (T.byp_lead + abs(T.ssv_to_prv) + T.prv_dead + T.motor + T.byp_gap + T.dwell);
tLog = (tRun + T.p_post) / 1000;
if tLog * pHz > logCapacity, pHz = max(10, floor(logCapacity / tLog / 10) * 10); end
fprintf("%d speeds x about %.0f s, logging at %d Hz\n", numel(speeds), tLog, pHz);
setup = ["set p_hz " + pHz; "set p_log 1"];
for f = string(fieldnames(T))', setup(end+1) = "set " + f + " " + T.(f); end %#ok<SAGROW>
for f = string(fieldnames(A))', setup(end+1) = "set " + f + " " + A.(f); end %#ok<SAGROW>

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
stamp = string(datetime("now","Format","yyyyMMdd_HHmmss"));

%% Run: rails, then every speed (save after; on error stop and save what there is)
cal = struct("rail", {}, "psi", {});
R = struct("speed", {}, "raw", {}, "csv", {}, "P", {}, "E", {}, "pStart", {});
runErr = [];
try
    writeline(s, "maxon off"); [~, buf] = readQuiet(s, buf, 0.3);
    [~, buf] = sendSettings(s, buf, "set p_post " + calHoldMs);
    writeline(s, "status"); [st, buf] = readQuiet(s, buf, 0.5);
    r = "a"; if any(contains(st, "PRV rail A ")), r = "b"; end
    for k = 1:calN
        if k > 1, if r == "a", r = "b"; else, r = "a"; end, end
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

    prev = "off";
    for k = 1:numel(speeds)
        sp = speeds(k);
        if sp ~= "off" && prev ~= "off" && sign(str2double(sp)) ~= sign(str2double(prev))
            writeline(s, "maxon 0"); [~, buf] = readQuiet(s, buf, 1.0);   % firmware: direction via 0
        end
        writeline(s, "maxon " + sp); [mr, buf] = readQuiet(s, buf, 0.3);
        if any(contains(mr, ["maxon needs", "Direction change", "Unknown", "Busy"]))
            error("Pico refused ""maxon %s"": %s", sp, strjoin(mr, " | "));
        end
        prev = sp;
        pause(maxonSettle);
        writeline(s, "p"); [pr, buf] = readQuiet(s, buf, 0.3);
        pLine = strjoin(pr(contains(pr, "speed")), " ");
        fprintf("[%d/%d] Maxon %s: %s\n", k, numel(speeds), sp, pLine);
        writeline(s, runCmd);
        [rk, ck, buf] = collectRun(s, buf, tLog + 120);
        [Pk, Ek] = parseRun(rk, ck);
        R(end+1) = struct("speed", sp, "raw", rk, "csv", ck, "P", Pk, "E", Ek, "pStart", pLine); %#ok<SAGROW>
        if sp ~= "off" && height(Pk) > 0
            mSpeed = median(Pk.speed_rpm);
            if abs(mSpeed - str2double(sp)) > 0.25 * abs(str2double(sp))
                warning("Maxon %s rpm: median measured speed was %.0f rpm. ESCON fault?", sp, mSpeed);
            end
        end
    end
catch runErr
    try, writeline(s, "stop"); pause(0.3); catch, end
    fprintf(2, 'Stopped: sent "stop" (all coils off, Maxon disabled). Saving what was collected.\n');
end
try, writeline(s, "maxon off"); [~, buf] = readQuiet(s, buf, 0.3); catch, end

%% Save, then plot
base = fullfile(outDir, stamp + "_sweep");
allRaw = statusTxt(:);
for k = 1:numel(R), allRaw = [allRaw; "## Maxon " + R(k).speed; R(k).raw(:)]; end %#ok<AGROW>
fid = fopen(base + "_raw.txt", "w"); fprintf(fid, "%s\n", allRaw); fclose(fid);
R = rmfield(R, {'raw', 'csv'});
info = struct("port",port,"runCmd",runCmd,"speeds",speeds,"timing",T,"auto",A,"cal",cal, ...
              "p_hz",pHz,"status",statusTxt,"date",datetime("now"));
save(base + ".mat", "R", "info");
fprintf("Saved %d speed runs to %s.mat\n", numel(R), base);
if ~isempty(R), plot_sweep(base + ".mat"); end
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
