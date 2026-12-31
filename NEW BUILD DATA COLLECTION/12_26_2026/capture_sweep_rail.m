%% capture_sweep_rail.m - repeat a capture_sweep.m run with the Trafag on the RAIL
% Move the GP26 Trafag from the chamber to the rail first. The Pico cannot then tell
% when the chamber has reached the rail, so ssv_auto is switched OFF and every soft
% switch instead keeps the SSV open exactly as long as the same switch did in the
% chamber sweep (refFile): same speeds, same order, same SSV-open time per switch.
% No reflash needed (2026-12-28 firmware).
%
% The firmware has one 'motor' value, so the switches are sent one at a time
% ("switch b", "switch a", ...) with "set motor <ms>" before each. The Maxon keeps
% running between them. The pause between switches is dwell plus the data transfer
% (about 1 s instead of 0.5 s); the rail has settled by then.
%
% Saves data/<time>_sweep_rail.mat: R(k).P has rail_psi (NOT chamber_psi), speed_rpm,
% torque_nm; R(k).E has the coil events, switch_no 1..10; R(k).motor_ms the times used.
% info.pressure_sensor = "rail", info.refFile = the chamber sweep it repeats.
% Plots with plot_sweep(file) at the end.

%% Settings
port        = "COM6";
refFile     = "20261228_100411_sweep.mat";   % chamber sweep to repeat ("" = newest *_sweep.mat)
speeds      = [];                  % [] = the reference's speeds, or e.g. ["off", 300, 600]
startRail   = "a";                 % as "cycle a 10": start on A, first switch goes to B
nSwitch     = 10;                  % switches per speed
pHz         = 1000;
maxonSettle = 3;
maxonLimit  = 1924;
outDir      = fullfile(fileparts(mfilename("fullpath")), "data");
calN        = 4;                   % direct switches to read the two rails (Maxon off)
calHoldMs   = 1500;
calAvgMs    = 500;

%% Reference: timing and per-switch SSV-open times
if strlength(refFile) == 0
    d = dir(fullfile(outDir, "*_sweep.mat"));
    if isempty(d), error("No *_sweep.mat in %s", outDir); end
    [~, i] = max([d.datenum]); refFile = string(d(i).name);
end
refPath = refFile; if ~isfile(refPath), refPath = fullfile(outDir, refFile); end
Ref = load(refPath);
T = Ref.info.timing;               % same timing as the chamber sweep
refSpeeds = string({Ref.R.speed});
if isempty(speeds), speeds = refSpeeds; end
speeds = string(speeds);
motorMs = zeros(numel(speeds), nSwitch);   % 'motor' for each switch
for k = 1:numel(speeds)
    kr = find(refSpeeds == speeds(k), 1);
    if isempty(kr), error("Speed %s is not in %s", speeds(k), refFile); end
    E = Ref.R(kr).E; coil = string(E.coil);
    up = nan(1, 0); dn = nan(1, 0); m = nan(1, nSwitch);
    for n = 1:nSwitch
        e = E.switch_no == n;
        iOn  = find(e & E.on  & startsWith(coil, "SSV"), 1);
        iOff = find(e & ~E.on & startsWith(coil, "SSV"), 1);
        iPrv = find(e & E.on  & startsWith(coil, "PRV"), 1);
        if isempty(iOn) || isempty(iOff) || isempty(iPrv), continue, end
        % firmware: SSV centre = max(SSV on, PRV on) + motor
        m(n) = round(1000 * (E.t_s(iOff) - max(E.t_s(iOn), E.t_s(iPrv))));
        if mod(n, 2) == 1, up(end+1) = m(n); else, dn(end+1) = m(n); end %#ok<AGROW>
    end
    % a switch missing from the reference gets the mean of its direction
    m(isnan(m) & mod(1:nSwitch, 2) == 1) = round(mean(up));
    m(isnan(m) & mod(1:nSwitch, 2) == 0) = round(mean(dn));
    if any(isnan(m)), error("No SSV times for speed %s in %s", speeds(k), refFile); end
    motorMs(k, :) = max(0, m);
    fprintf("Maxon %-5s motor ms: %s\n", speeds(k), strjoin(string(motorMs(k, :)), " "));
end
for v = speeds(speeds ~= "off")
    r = str2double(v);
    if isnan(r) || r ~= round(r) || abs(r) > maxonLimit
        error("speeds: ""%s"" must be ""off"" or a whole number from -%d to %d", v, maxonLimit, maxonLimit);
    end
end

T.p_post = T.dwell;                % each switch logs for dwell after the bypass opens
setup = ["set p_hz " + pHz; "set p_log 1"; "set ssv_auto 0"];
for f = string(fieldnames(T))', setup(end+1) = "set " + f + " " + T.(f); end %#ok<SAGROW>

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

%% Run
cal = struct("rail", {}, "psi", {});
R = struct("speed", {}, "P", {}, "E", {}, "motor_ms", {}, "pStart", {});
rawAll = statusTxt(:);
runErr = [];
other = @(r) string(setdiff(["a" "b"], r));
try
    writeline(s, "maxon off"); [~, buf] = readQuiet(s, buf, 0.3);
    % rails, read directly now that the sensor is on the rail (SSV centred, bypass open)
    [~, buf] = sendSettings(s, buf, "set p_post " + calHoldMs);
    writeline(s, "status"); [st, buf] = readQuiet(s, buf, 0.5);
    r = "a"; if any(contains(st, "PRV rail A ")), r = "b"; end
    for k = 1:calN
        if k > 1, r = other(r); end
        writeline(s, "direct " + r);
        [rk, ck, buf] = collectRun(s, buf, 60);
        [Pk, ~] = parseRun(rk, ck);
        m = Pk.t_s >= Pk.t_s(end) - calAvgMs / 1000;
        cal(end+1) = struct("rail", r, "psi", mean(Pk.rail_psi(m))); %#ok<SAGROW>
    end
    railA = mean([cal([cal.rail] == "a").psi]);  railB = mean([cal([cal.rail] == "b").psi]);
    fprintf("Rails: A = %.0f psi, B = %.0f psi\n", railA, railB);
    [~, buf] = sendSettings(s, buf, "set p_post " + T.p_post);
    onRail = r;

    prev = "off";
    for k = 1:numel(speeds)
        sp = speeds(k);
        if onRail ~= startRail       % SSV centred + bypass open, as the cycle's first move
            writeline(s, "direct " + startRail); [~, ~, buf] = collectRun(s, buf, 60);
            onRail = startRail;
        end
        if sp ~= "off" && prev ~= "off" && sign(str2double(sp)) ~= sign(str2double(prev))
            writeline(s, "maxon 0"); [~, buf] = readQuiet(s, buf, 1.0);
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
        Pall = table(); Eall = table(); tOff = 0;
        rawAll(end+1) = "## Maxon " + sp; %#ok<SAGROW>
        for n = 1:nSwitch
            r = other(onRail);
            [~, buf] = sendSettings(s, buf, "set motor " + motorMs(k, n));
            writeline(s, "switch " + r);
            [rk, ck, buf] = collectRun(s, buf, 60);
            rawAll = [rawAll; "## switch " + n + " motor " + motorMs(k, n); rk(:)]; %#ok<AGROW>
            [Pk, Ek] = parseRun(rk, ck);
            if height(Pk) == 0, error("No data from switch %d at Maxon %s", n, sp); end
            Pk.t_s = Pk.t_s + tOff;  Ek.t_s = Ek.t_s + tOff;  Ek.switch_no(:) = n;
            Pall = [Pall; Pk]; Eall = [Eall; Ek]; %#ok<AGROW>
            tOff = Pk.t_s(end) + 0.1;            % recordings laid end to end, 0.1 s apart
            onRail = r;
        end
        R(end+1) = struct("speed", sp, "P", Pall, "E", Eall, "motor_ms", motorMs(k, :), "pStart", pLine); %#ok<SAGROW>
        if sp ~= "off"
            mSpeed = median(Pall.speed_rpm);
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
base = fullfile(outDir, stamp + "_sweep_rail");
fid = fopen(base + "_raw.txt", "w"); fprintf(fid, "%s\n", rawAll); fclose(fid);
A = struct("ssv_auto", 0, "rail_a_psi", round(mean([cal([cal.rail] == "a").psi])), ...
           "rail_b_psi", round(mean([cal([cal.rail] == "b").psi])));
info = struct("port",port,"pressure_sensor","rail","refFile",refFile,"speeds",speeds, ...
              "nSwitch",nSwitch,"startRail",startRail,"timing",T,"auto",A,"cal",cal, ...
              "motorMs",motorMs,"p_hz",pHz,"status",statusTxt,"date",datetime("now"));
save(base + ".mat", "R", "info");
fprintf("Saved %d speed runs to %s.mat\n", numel(R), base);
if ~isempty(R), plot_sweep(base + ".mat"); end
if ~isempty(runErr), rethrow(runErr); end

% Send "set" lines and stop on any refusal.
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

% CSV lines -> P (t_s, rail_psi, speed_rpm, torque_nm); coil lines -> E.
function [P, E] = parseRun(raw, csv)
if isempty(csv), v = zeros(0,4); else, v = double(split(csv(:), ",")); end
if numel(csv) == 1, v = v.'; end
P = table(v(:,1)/1e6, v(:,2), v(:,3), v(:,4), ...
          'VariableNames', ["t_s","rail_psi","speed_rpm","torque_nm"]);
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
