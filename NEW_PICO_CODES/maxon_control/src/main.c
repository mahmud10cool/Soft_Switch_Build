// main.c - Pico 2 that only runs and records the Maxon EC 90 flat (ESCON 50/5).
//
// Control: enable, direction and an analog speed set value to the ESCON, which
//   closes the speed loop itself. Data: actual speed and current from the ESCON's
//   two analog outputs. No valves and no pressure on this Pico.
//
// The motor is DISABLED (shaft coasts) at power-up, after a reset, on "stop",
// Ctrl+C or the STOP button, and when the serial port closes (usb_stop).
//
// Commands over USB serial; type "help". Data is sent live while logging:
//   t_us,cmd_rpm,speed_rpm,current_a,enabled
// Lines that start with a digit are data. Everything else is text.

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "hardware/adc.h"
#include "hardware/gpio.h"
#include "hardware/pwm.h"
#include "hardware/sync.h"
#include "hardware/watchdog.h"
#include "pico/stdio_usb.h"
#include "pico/stdlib.h"
#include "tusb.h"

#include "config.h"

// ---------------------------------------------------------------------------
// Run-time parameters
// ---------------------------------------------------------------------------
typedef struct { const char *name; int32_t value, min, max; const char *help; } param_t;
enum { P_LOG_HZ, P_RAMP, P_MAXON_MAX, P_USB_STOP, NUM_PARAMS };
static param_t params[NUM_PARAMS] = {
    [P_LOG_HZ]    = {"log_hz",    DEF_LOG_HZ, 10, 2000, "Hz, logging rate"},
    [P_RAMP]      = {"ramp",      DEF_RAMP, 50, 100000, "rpm/s, how fast the speed command moves"},
    [P_MAXON_MAX] = {"maxon_max", DEF_MAXON_MAX, 0, ESCON_RPM_AT_FULL, "rpm, highest speed accepted"},
    [P_USB_STOP]  = {"usb_stop",  DEF_USB_STOP, 0, 1, "1: motor off when the serial port closes"},
};
#define PRM(i) (params[i].value)

// ---------------------------------------------------------------------------
// Motor: EN -> DigIN1, DIR -> DigIN2, filtered PWM -> AnIN1
// ---------------------------------------------------------------------------
#define PWM_STEPS 4096u          // 12 bit, 150 MHz / 4096 = 36.6 kHz

static volatile bool m_enabled;
static volatile float m_cmd;     // speed command now, rpm (signed, moves along the ramp)
static float m_target;           // speed asked for, rpm (signed)

static void motor_write(void) {
    float rpm = m_enabled ? m_cmd : 0.0f;
    float v = (rpm < 0 ? -rpm : rpm) * ESCON_V_AT_FULL / (float)ESCON_RPM_AT_FULL;
    uint32_t level = (uint32_t)(v / (PIN_HIGH_V * ESCON_FILTER_GAIN) * (float)PWM_STEPS + 0.5f);
    if (level > PWM_STEPS) level = PWM_STEPS;
    pwm_set_gpio_level(PIN_ESCON_SPEED, (uint16_t)level);
    gpio_put(PIN_ESCON_DIR, m_enabled && (rpm < 0) != (MAXON_DIR_INVERT != 0));
    gpio_put(PIN_ESCON_EN, m_enabled);
}

static void motor_off(void) {
    m_enabled = false;
    m_cmd = m_target = 0;
    motor_write();
}

static void out_low(uint pin) {
    gpio_init(pin);
    gpio_put(pin, 0);
    gpio_set_dir(pin, GPIO_OUT);
}

static void motor_init(void) {
    out_low(PIN_ESCON_EN);       // disabled before anything else
    out_low(PIN_ESCON_DIR);
    gpio_set_function(PIN_ESCON_SPEED, GPIO_FUNC_PWM);
    pwm_config cfg = pwm_get_default_config();
    pwm_config_set_clkdiv_int(&cfg, 1);
    pwm_config_set_wrap(&cfg, PWM_STEPS - 1u);
    pwm_init(pwm_gpio_to_slice_num(PIN_ESCON_SPEED), &cfg, true);
    gpio_set_drive_strength(PIN_ESCON_SPEED, GPIO_DRIVE_STRENGTH_12MA);
    motor_off();
}

// Moves the command toward the target. A reversal passes through 0 rpm.
static void motor_service(uint64_t now) {
    static uint64_t t_prev;
    if (now - t_prev < 1000) return;
    float dt = (float)(now - t_prev) * 1e-6f;
    t_prev = now;
    if (!m_enabled || m_cmd == m_target) return;
    if (dt > 0.01f) dt = 0.01f;
    float step = (float)PRM(P_RAMP) * dt, d = m_target - m_cmd;
    m_cmd = d > step ? m_cmd + step : d < -step ? m_cmd - step : m_target;
    motor_write();
}

// Highest speed the filter can ask for (Pico pin high x filter gain).
static long motor_limit(void) {
    float v = PIN_HIGH_V * ESCON_FILTER_GAIN;
    long lim = v >= ESCON_V_AT_FULL ? ESCON_RPM_AT_FULL : (long)(v / ESCON_V_AT_FULL * ESCON_RPM_AT_FULL);
    return lim < PRM(P_MAXON_MAX) ? lim : PRM(P_MAXON_MAX);
}

// ---------------------------------------------------------------------------
// Speed and current inputs
// ---------------------------------------------------------------------------
_Static_assert(ADC_OVERSAMPLE >= 1 && ADC_OVERSAMPLE <= 16, "ADC_OVERSAMPLE must be 1..16");
static float off_speed, off_current;      // set by "zero", subtracted from the readings

static uint32_t adc_sum(uint ch, int n) {
    adc_select_input(ch);
    uint32_t sum = 0;
    for (int i = 0; i < n; i++) sum += adc_read();
    return sum;
}
static float to_volts(uint32_t sum, int n) { return (float)sum * ADC_VREF_V / 4096.0f / (float)n; }
static float to_rpm(float v) {
    return ESCON_SPEED_AT_V0 + v * (ESCON_SPEED_AT_V1 - ESCON_SPEED_AT_V0) / ESCON_AOUT_V1 - off_speed;
}
static float to_amps(float v) {
    return ESCON_CURRENT_AT_V0 + v * (ESCON_CURRENT_AT_V1 - ESCON_CURRENT_AT_V0) / ESCON_AOUT_V1 - off_current;
}

// ---------------------------------------------------------------------------
// Logging: a timer fills the ring buffer, the main loop sends it over USB
// ---------------------------------------------------------------------------
typedef struct { uint32_t t_us; float cmd; uint16_t spd, cur; bool en; } sample_t;
static sample_t ring[LOG_BUF_SAMPLES];
static volatile uint32_t r_head, r_tail, r_lost;   // head: timer writes, tail: main loop reads
static volatile uint16_t last_spd, last_cur;
static bool log_on;                // timer running
static bool log_open;              // CSV_BEGIN sent, CSV_END not yet
static uint64_t log_t0, log_t_out, log_stop_at;
static uint32_t log_sent, log_t_last;
static repeating_timer_t log_timer;

static bool log_tick(repeating_timer_t *rt) {
    (void)rt;
    uint32_t t = (uint32_t)(time_us_64() - log_t0);
    uint16_t sp = (uint16_t)adc_sum(ADC_CH_SPEED, ADC_OVERSAMPLE);
    uint16_t cu = (uint16_t)adc_sum(ADC_CH_CURRENT, ADC_OVERSAMPLE);
    last_spd = sp;
    last_cur = cu;
    uint32_t h = r_head;
    if (h - r_tail >= LOG_BUF_SAMPLES) { r_lost++; return true; }
    ring[h % LOG_BUF_SAMPLES] = (sample_t){t, m_cmd, sp, cu, m_enabled};
    __dmb();
    r_head = h + 1;
    return true;
}

static void log_start(uint32_t ms) {               // ms = 0: until "log off"
    if (log_open) { printf("Busy: already logging (\"log off\" ends it)\n"); return; }
    r_head = r_tail = r_lost = 0;
    log_sent = log_t_last = 0;
    log_t_out = 0;
    printf("CSV_BEGIN %ld Hz\nt_us,cmd_rpm,speed_rpm,current_a,enabled\n", (long)PRM(P_LOG_HZ));
    log_t0 = time_us_64();
    log_stop_at = ms ? log_t0 + (uint64_t)ms * 1000u : UINT64_MAX;
    log_open = log_on = true;
    log_tick(NULL);
    if (!add_repeating_timer_us(-(int64_t)(1000000 / PRM(P_LOG_HZ)), log_tick, NULL, &log_timer)) {
        log_on = false;
        printf("Unknown error: no timer for logging\n");
    }
}

static void log_stop(void) {
    if (log_on) cancel_repeating_timer(&log_timer);
    log_on = false;
}

// Sends only what the USB buffer can take, so a slow PC never blocks the motor
// commands. Samples wait in the ring meanwhile.
static void log_service(uint64_t now) {
    if (!log_open) return;
    if (log_on && now >= log_stop_at) log_stop();
    char s[72];
    while (r_tail != r_head && tud_cdc_write_available() >= sizeof s) {
        sample_t d = ring[r_tail % LOG_BUF_SAMPLES];
        r_tail = r_tail + 1;
        log_t_out += (uint32_t)(d.t_us - log_t_last);    // 32-bit time wraps after 71 min
        log_t_last = d.t_us;
        snprintf(s, sizeof s, "%llu,%.1f,%.1f,%.3f,%d\n", (unsigned long long)log_t_out, (double)d.cmd,
                 (double)to_rpm(to_volts(d.spd, ADC_OVERSAMPLE)),
                 (double)to_amps(to_volts(d.cur, ADC_OVERSAMPLE)), d.en);
        printf("%s", s);
        log_sent++;
    }
    if (!log_on && r_tail == r_head) {
        log_open = false;
        printf("CSV_END %lu samples, %lu lost\n", (unsigned long)log_sent, (unsigned long)r_lost);
    }
}

static void read_now(int n, float *vs, float *vc) {
    if (log_on) {                 // the ADC belongs to the logger: use its last sample
        *vs = to_volts(last_spd, ADC_OVERSAMPLE);
        *vc = to_volts(last_cur, ADC_OVERSAMPLE);
    } else {
        *vs = to_volts(adc_sum(ADC_CH_SPEED, n), n);
        *vc = to_volts(adc_sum(ADC_CH_CURRENT, n), n);
    }
}

static void print_readings(void) {
    float vs, vc;
    read_now(256, &vs, &vc);
    printf("speed %7.1f rpm (%.3f V)  current %6.3f A (%.3f V)  command %.0f rpm%s\n",
           (double)to_rpm(vs), (double)vs, (double)to_amps(vc), (double)vc, (double)m_cmd,
           m_enabled ? "" : ", DISABLED");
}

// ---------------------------------------------------------------------------
// Commands
// ---------------------------------------------------------------------------
static bool watch_on;

static void stop_all(const char *why) {
    motor_off();
    printf("MOTOR DISABLED (%s): shaft coasts\n", why);
}

static void print_motor(void) {
    if (!m_enabled) printf("Maxon: DISABLED (coasting)\n");
    else printf("Maxon: ENABLED, going to %.0f rpm%s\n", (double)m_target,
                m_target == 0 ? " and HOLDING there; 'maxon off' to coast" : "");
}

static void cmd_maxon(const char *a) {
    if (!a) { print_motor(); return; }
    if (!strcmp(a, "off")) { motor_off(); print_motor(); return; }
    char *end;
    long rpm = strtol(a, &end, 10), lim = motor_limit();
    if (end == a || *end || rpm < -lim || rpm > lim) {
        printf("maxon must be -%ld to %ld rpm, or off\n", lim, lim);
        return;
    }
    m_target = (float)rpm;
    if (!m_enabled) { m_cmd = 0; m_enabled = true; motor_write(); }
    print_motor();
}

// Average with the motor off and the shaft still, and take that as 0 rpm and 0 A.
static void cmd_zero(void) {
    if (m_enabled) { printf("zero must be done with the motor off ('maxon off')\n"); return; }
    if (log_open) { printf("Busy: logging\n"); return; }
    float ss = 0, sc = 0, lo = 1e9f, hi = -1e9f;
    float old_speed = off_speed, old_current = off_current;
    off_speed = off_current = 0;
    for (int i = 0; i < 500; i++) {
        float vs, vc;
        read_now(16, &vs, &vc);
        float r = to_rpm(vs);
        ss += r;
        sc += to_amps(vc);
        if (r < lo) lo = r;
        if (r > hi) hi = r;
        sleep_ms(1);
        watchdog_update();
    }
    ss /= 500; sc /= 500;
    if (ss < -150 || ss > 150 || sc < -1 || sc > 1 || hi - lo > 150) {
        off_speed = old_speed;
        off_current = old_current;
        printf("zero must be refused: read %.0f rpm (%.0f to %.0f) and %.2f A. Shaft still turning, or J6 wiring?\n",
               (double)ss, (double)lo, (double)hi, (double)sc);
        return;
    }
    off_speed = ss;
    off_current = sc;
    printf("Zeroed: removed %.1f rpm and %.3f A\n", (double)ss, (double)sc);
}

static void cmd_set(const char *name, const char *val) {
    for (int i = 0; name && i < NUM_PARAMS; i++) {
        if (strcmp(name, params[i].name)) continue;
        char *end;
        long v = val ? strtol(val, &end, 10) : 0;
        if (!val || end == val || *end || v < params[i].min || v > params[i].max)
            printf("%s must be %ld to %ld\n", name, (long)params[i].min, (long)params[i].max);
        else if (i == P_LOG_HZ && log_open)
            printf("Busy: logging\n");
        else {
            params[i].value = (int32_t)v;
            printf("%s = %ld\n", name, v);
        }
        return;
    }
    printf("Unknown setting. Names: log_hz ramp maxon_max usb_stop\n");
}

static void print_status(void) {
    print_motor();
    print_readings();
    printf("Zero offsets: %.1f rpm, %.3f A. ADC_VREF %.3f V, pin high %.3f V. Logging %s\n",
           (double)off_speed, (double)off_current, (double)ADC_VREF_V, (double)PIN_HIGH_V, log_on ? "on" : "off");
    for (int i = 0; i < NUM_PARAMS; i++)
        printf("  %-10s %6ld   %s\n", params[i].name, (long)params[i].value, params[i].help);
}

static void print_help(void) {
    printf("\nMAXON PICO (EC 90 flat, ESCON 50/5)\n"
           "  maxon <rpm>     run, e.g. maxon 800 or maxon -800\n"
           "  maxon 0         hold the shaft at 0 rpm\n"
           "  maxon off       disable, shaft coasts\n"
           "  stop            same as maxon off (also Ctrl+C or the STOP button)\n"
           "  p               speed and current now\n"
           "  watch           speed and current 5 times a second, again to end\n"
           "  zero            take the present reading as 0 rpm, 0 A (motor off, shaft still)\n"
           "  log on|off      send data live as CSV\n"
           "  rec <ms>        log for this long\n"
           "  set <name> <v>  change a setting; status lists them\n"
           "  status, help\n");
}

static void handle_line(char *line) {
    char *c = strtok(line, " \t"), *a = strtok(NULL, " \t"), *b = strtok(NULL, " \t");
    if (!c) return;
    if (!strcmp(c, "stop")) stop_all("stop");
    else if (!strcmp(c, "maxon")) cmd_maxon(a);
    else if (!strcmp(c, "p")) print_readings();
    else if (!strcmp(c, "watch")) { watch_on = !watch_on; printf("watch %s\n", watch_on ? "on" : "off"); }
    else if (!strcmp(c, "zero")) cmd_zero();
    else if (!strcmp(c, "log") && a && !strcmp(a, "on")) log_start(0);
    else if (!strcmp(c, "log") && a && !strcmp(a, "off")) { if (log_open) log_stop(); else printf("Not logging\n"); }
    else if (!strcmp(c, "rec")) {
        long ms = a ? strtol(a, NULL, 10) : 0;
        if (ms < 1 || ms > 3600000) printf("rec must be 1 to 3600000 ms\n");
        else log_start((uint32_t)ms);
    }
    else if (!strcmp(c, "set")) cmd_set(a, b);
    else if (!strcmp(c, "status")) print_status();
    else if (!strcmp(c, "help")) print_help();
    else printf("Unknown command: %s (type help)\n", c);
}

// ---------------------------------------------------------------------------
int main(void) {
    motor_init();
    out_low(PIN_LED);
    gpio_init(PIN_BTN_STOP);
    gpio_pull_up(PIN_BTN_STOP);
    adc_init();
    adc_gpio_init(PIN_ESCON_SPEED_IN);
    adc_gpio_init(PIN_ESCON_CURRENT_IN);
    stdio_init_all();
    bool wd_reset = watchdog_caused_reboot();
    watchdog_enable(WATCHDOG_MS, true);

    char line[80];
    size_t len = 0;
    bool was_connected = false, btn_was = false;
    uint64_t t_gone = 0, t_watch = 0, t_banner = 0, t_btn = 0;

    while (true) {
        watchdog_update();
        uint64_t now = time_us_64();
        motor_service(now);
        log_service(now);

        // Serial port opened: greet. Closed for 0.2 s: motor off, end the log.
        bool con = stdio_usb_connected();
        if (con && !was_connected) t_banner = now + 300000;
        if (con) t_gone = now;
        else {
            if (m_enabled && PRM(P_USB_STOP) && now - t_gone > 200000) motor_off();
            if (log_open && now - t_gone > 200000) { log_stop(); r_tail = r_head; log_open = false; }
            watch_on = false;
            len = 0;
        }
        was_connected = con;
        if (con && t_banner && now >= t_banner) {
            t_banner = 0;
            if (wd_reset) printf("*** Restarted by the watchdog: motor disabled ***\n");
            wd_reset = false;
            printf("Maxon Pico ready. Type help.\n");
        }

        // STOP button, 5 ms debounce
        bool btn = !gpio_get(PIN_BTN_STOP);
        if (!btn) { t_btn = now; btn_was = false; }
        else if (!btn_was && now - t_btn > 5000) { btn_was = true; stop_all("STOP button"); }

        if (watch_on && !log_open && now >= t_watch) { print_readings(); t_watch = now + 200000; }

        int ch = getchar_timeout_us(0);
        if (ch == 3) { len = 0; stop_all("Ctrl+C"); }
        else if (ch == '\r' || ch == '\n') {
            if (len) { line[len] = 0; len = 0; handle_line(line); }
        } else if (ch >= 32 && ch < 127 && len < sizeof line - 1) line[len++] = (char)ch;

        // LED: solid while the motor is enabled, short blink once a second otherwise
        gpio_put(PIN_LED, m_enabled || now % 1000000 < 5000);
    }
}
