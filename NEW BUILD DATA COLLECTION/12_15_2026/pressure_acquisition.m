clc; clear; close all;
%% capture_run.m - run a sequence on the valve-control Pico and save the data
% Close the VS Code serial monitor first (only one program can hold the port).
% Saves  data/<time>_<cmd>_raw.txt, _pressure.csv, _coil_events.csv and .mat, then plots.

%% Settings
port     = "COM6";                 % Pico's port (Device Manager / serialportlist)
setup    = ["set p_hz 1000"];      % any "set ..." commands to send first ("" for none)
runCmd   = "cycle a 10";           % switch a|b, direct a|b or cycle a|b [n]
maxWait  = 300;                    % s, give up after this long
outDir   = fullfile(fileparts(mfilename("fullpath")), "data");

%% Open port
% The Pico ends each reply with a "> " prompt that has no newline, so the script
% reads raw characters and splits lines itself instead of using readline.
fprintf("Ports: %s\n", strjoin(serialportlist("available"), ", "));
s = serialport(port, 115200, "Timeout", 0.2);
configureTerminator(s, "LF");
setDTR(s, true);                   % Pico USB serial only sends once DTR is set
cleanup = onCleanup(@() delete(s));
pause(2); flush(s);

send = @(c) writeline(s, c);
buf = "";
for c = setup(setup ~= ""), send(c); [~, buf] = readQuiet(s, buf, 0.5); end
send("status"); [statusTxt, buf] = readQuiet(s, buf, 0.5);
if ~any(contains(statusTxt, "PRV rail"))
    error("No reply to ""status"" on %s. Wrong port, or the new firmware isn't flashed?", port);
end

%% Run and collect
send(runCmd);
raw = strings(0,1); csv = strings(0,1); inCSV = false; csvDone = false;
tEnd = NaN; t0 = tic;
while toc(t0) < maxWait
    [lns, buf] = pullLines(s, buf);
    if isempty(lns)
        if ~isnan(tEnd) && toc(t0) - tEnd > 3, break; end   % no CSV coming (p_log 0)
        pause(0.01); continue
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
if ~csvDone && isnan(tEnd), warning("Sequence did not finish within %d s", maxWait); end

%% Save the raw serial text first, so nothing is lost if parsing fails
if ~isfolder(outDir), mkdir(outDir); end
base = fullfile(outDir, string(datetime("now","Format","yyyyMMdd_HHmmss")) + "_" + ...
                regexprep(runCmd, "\W+", "_"));
fid = fopen(base + "_raw.txt", "w"); fprintf(fid, "%s\n", [string(statusTxt(:)); string(raw(:))]); fclose(fid);

%% Parse
% Pressure: t_us,rail_psi,chamber_psi
if isempty(csv), v = zeros(0,3); else, v = double(split(csv(:), ",")); end
if numel(csv) == 1, v = v.'; end
P = table(v(:,1)/1e6, v(:,2), v(:,3), 'VariableNames', ["t_s","rail_psi","chamber_psi"]);

% Coil log lines:  "#3  t =    2550000 us  SSV_a  ON"  or  "t = ... us  PRV_a  off"
% (\d*) always takes part in the match, so every hit gives exactly 4 tokens.
tok = regexp(raw, "^#?(\d*)\s*t =\s*(-?\d+) us\s+(\S+)\s+(ON|off)$", "tokens", "once");
tok = tok(~cellfun(@isempty, tok));
tok = reshape(string(vertcat(tok{:})), [], 4);
sw = double(tok(:,1)); sw(isnan(sw)) = 0;
E = table(double(tok(:,2))/1e6, sw, tok(:,3), tok(:,4) == "ON", ...
          'VariableNames', ["t_s","switch_no","coil","on"]);

%% Save
writetable(P, base + "_pressure.csv");
writetable(E, base + "_coil_events.csv");
info = struct("port",port,"runCmd",runCmd,"setup",setup,"status",statusTxt, ...
              "raw",raw,"date",datetime("now"));
save(base + ".mat", "P", "E", "info");
fprintf("Saved %d pressure samples and %d coil events to\n  %s.*\n", height(P), height(E), base);

%% Plot
figure("Name", runCmd); hold on; grid on
plot(P.t_s, P.rail_psi, "DisplayName", "Rail");
plot(P.t_s, P.chamber_psi, "DisplayName", "Chamber");
on = E(E.on, :);
cols = struct("PRV_a","k","PRV_b","k","SSV_a","b","SSV_b","b","BYP","r");
for k = 1:height(on)
    xline(on.t_s(k), "--", on.coil(k), "Color", cols.(char(on.coil(k))), ...
          "HandleVisibility", "off", "LabelOrientation", "horizontal", "FontSize", 7);
end
xlabel("Time from SYNC (s)"); ylabel("Pressure (psi)"); legend("Location", "best")
title(runCmd + " (dashed: coil ON; black PRV, blue SSV, red bypass)")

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
