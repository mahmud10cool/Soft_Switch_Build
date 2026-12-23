// main.c - Pico 2 valve controller for the hydraulic soft-switch testbed.
//
// Valves
//   PRV    Parker D1FSE01 4/3 closed centre (rail selector), 2 coils, MDD10A #1
//   SSV    Vickers DG4V-3-8C 4/3 tandem centre (soft-switch valve), 2 coils, MDD10A #2
//   BYPASS Rexroth 4WE6D 4/2 spring return, 1 coil, Pololu Dual G2 24v14 (M1)
//
// Bypass: Vickers DG4V-3-6C float-centre 4/3 valve on the Pololu (since
//   2026-12-22). A = rail-side node N1, P = chamber N2, B and T plugged.
//   "Open" coil on = P-A = bypass OPEN. Centre = P blocked = CLOSED.
//   "Close" coil on = P-B (plugged) = also CLOSED (only used if byp_hold_closed).
//   byp_swap picks which Pololu channel is the open coil (0: M1, 1: M2).
//   The two channels are never on together.
// Rule: the bypass path is only open while the SSV is centred.
//
// Soft switch to rail X ("switch a" / "switch b" or the TRIGGER button),
// starting from SSV centred + bypass open (direct connection):
//   t = 0                          bypass closed
//   t = byp_lead                   SSV coil for X on (pressure difference on the motor)
//   t = ... + ssv_to_prv           old PRV coil off, new PRV coil on (after prv_dead)
//   t = PRV on + motor             SSV off (centre)
//   t = ... + byp_gap              bypass open
//
// Cycle ("cycle a 10"): PRV to the start rail (SSV centred, bypass on), then
//   10 alternating soft switches, the next one starting `dwell` after the
//   bypass reopens, then PRV to centre (all coils off: SSV centred, bypass open).
//
// Pressure: rail (GP26/ADC0) and chamber (GP27/ADC1) are sampled at `p_hz`
//   by a timer interrupt from the SYNC rising edge until `p_post` ms after the
//   sequence ends, then printed as CSV between CSV_BEGIN and CSV_END lines.
//   "p" prints both pressures now, "watch" streams them at 5 Hz.
//
// All commands come in over USB serial (115200, any terminal). Type "help".
// Every coil change during a sequence is time-stamped in microseconds relative
// to the rising edge of the SYNC output, and printed when the sequence ends.

#include <ctype.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "hardware/adc.h"
#include "hardware/clocks.h"
#include "hardware/gpio.h"
#include "hardware/pwm.h"
#include "hardware/watchdog.h"
#include "pico/stdlib.h"

#include "config.h"

// Pressure-triggered SSV centring (keeps the shaft turning one way).
#ifndef DEF_SSV_AUTO
#define DEF_SSV_AUTO        1    // 1: centre SSV when chamber reaches rail; 'motor' = backstop
#endif
#ifndef DEF_EQ_LEAD_MS
#define DEF_EQ_LEAD_MS     15    // centre this much early (SSV spool delay), by slope
#endif
#ifndef DEF_EQ_BAND_PSI
#define DEF_EQ_BAND_PSI    20    // treat |rail - chamber| below this as equal
#endif
#ifndef DEF_EQ_ARM_PSI
#define DEF_EQ_ARM_PSI    100    // trigger only after |rail - chamber| has exceeded this
#endif
#ifndef DEF_EQ_MIN_MS
#define DEF_EQ_MIN_MS       5    // start watching this long after SSV and PRV have both switched
#endif

// Pololu M2 (second bypass coil). Defaults so an older config.h still builds.
#ifndef PIN_BYP2_FLT
#define PIN_BYP2_FLT    19   // [25] <- M2FLT  (open drain, low = fault)
#endif
#ifndef PIN_BYP2_SLP
#define PIN_BYP2_SLP    20   // [26] -> M2SLP
#endif
#ifndef PIN_BYP2_DIR
#define PIN_BYP2_DIR    21   // [27] -> M2DIR
#endif
#ifndef PIN_BYP2_PWM
#define PIN_BYP2_PWM    22   // [29] -> M2PWM  (4.7k to GND)
#endif
#ifndef BYP2_DIR_INVERT
#define BYP2_DIR_INVERT  0
#endif
#ifndef DEF_BYP_SWAP
#define DEF_BYP_SWAP     0   // 0: M1 opens the bypass, 1: M2 opens it
#endif
#ifndef DEF_BYP_HOLD_CLOSED
#define DEF_BYP_HOLD_CLOSED 1   // 1: energise the other coil (M2) while the bypass is closed
#endif

// PRV coil limits (defaults here so the build works with an older config.h).
#ifndef COIL_SUPPLY_V
#define COIL_SUPPLY_V      12.0f   // coil supply volts: CHANGE if not 12 V
#endif
#ifndef PRV_COIL_OHM
#define PRV_COIL_OHM        1.87f
#endif
#ifndef PRV_COIL_MAX_A
#define PRV_COIL_MAX_A      2.7f
#endif
#ifndef PRV_DUTY_LIMIT
#define PRV_DUTY_LIMIT  ((int)(100.0f * PRV_COIL_MAX_A * PRV_COIL_OHM / COIL_SUPPLY_V))
#endif
#ifndef DEF_PRV_DUTY_PCT
#define DEF_PRV_DUTY_PCT   ((PRV_DUTY_LIMIT) < 40 ? (PRV_DUTY_LIMIT) : 40)
#endif
#ifndef DEF_PRV_BOOST_MS
#define DEF_PRV_BOOST_MS   100     // PRV switch-on boost at 100 % duty
#endif
#ifndef PRV_BOOST_MAX_MS
#define PRV_BOOST_MAX_MS   300     // hard cap on the boost length
#endif
#ifndef PRV_BOOST_MIN_GAP_MS
#define PRV_BOOST_MIN_GAP_MS 1000  // no second boost on the same coil within this time
#endif

// ---------------------------------------------------------------------------
// Coils
// ---------------------------------------------------------------------------
typedef enum { COIL_PRV_A, COIL_PRV_B, COIL_SSV_A, COIL_SSV_B, COIL_BYP, COIL_BYP2, NUM_COILS } coil_id_t;

typedef struct {
    const char *name;
    uint pwm_pin;
    uint dir_pin;
    bool on;
    bool holding;           // dropped to hold duty
    bool fast_off;          // reverse pulse in progress
    uint64_t t_on_us;
    uint64_t t_fast_off_end_us;
    uint64_t t_boost_us;    // PRV: when the last boost started (0 = never)
} coil_t;

static coil_t coils[NUM_COILS] = {
    [COIL_PRV_A] = {"PRV_a", PIN_PRV_A_PWM, PIN_PRV_A_DIR},
    [COIL_PRV_B] = {"PRV_b", PIN_PRV_B_PWM, PIN_PRV_B_DIR},
    [COIL_SSV_A] = {"SSV_a", PIN_SSV_A_PWM, PIN_SSV_A_DIR},
    [COIL_SSV_B] = {"SSV_b", PIN_SSV_B_PWM, PIN_SSV_B_DIR},
    [COIL_BYP]   = {"BYP_M1", PIN_BYP_PWM,  PIN_BYP_DIR},
    [COIL_BYP2]  = {"BYP_M2", PIN_BYP2_PWM, PIN_BYP2_DIR},
};

// ---------------------------------------------------------------------------
// Run-time parameters
// ---------------------------------------------------------------------------
#define MAX_CYCLE_N 50

typedef struct {
    const char *name;
    int32_t value;
    int32_t min, max;
    const char *help;
} param_t;

enum { P_BYP_LEAD, P_SSV_TO_PRV, P_PRV_DEAD, P_MOTOR, P_SSV_AUTO, P_EQ_LEAD, P_EQ_BAND, P_EQ_ARM,
       P_EQ_MIN, P_BYP_GAP, P_PULLIN, P_HOLD, P_FAST_OFF,
       P_EVENT_US, P_SSV_SWAP, P_DWELL, P_CYCLES, P_P_HZ, P_P_POST, P_P_LOG, P_PRV_DUTY, P_PRV_BOOST, P_BYP_SWAP, P_BYP_HOLD_CLOSED, NUM_PARAMS };

static param_t params[NUM_PARAMS] = {
    [P_BYP_LEAD]   = {"byp_lead",   DEF_BYP_LEAD_MS, 0, 5000, "ms, bypass closed -> SSV shift"},
    [P_SSV_TO_PRV] = {"ssv_to_prv", DEF_SSV_TO_PRV_MS, -5000, 60000, "ms, SSV shift -> PRV switch (negative: PRV first)"},
    [P_PRV_DEAD]   = {"prv_dead",   DEF_PRV_DEAD_MS, 0, 5000, "ms, old PRV coil off -> new PRV coil on"},
    [P_MOTOR]      = {"motor",      DEF_MOTOR_MS, 0, 600000, "ms, SSV+PRV switched -> SSV centre (max if ssv_auto)"},
    [P_SSV_AUTO]   = {"ssv_auto",   DEF_SSV_AUTO, 0, 1, "1: centre SSV when chamber = rail (motor = backstop)"},
    [P_EQ_LEAD]    = {"eq_lead",    DEF_EQ_LEAD_MS, 0, 200, "ms, ssv_auto: centre early by this (pressure slope)"},
    [P_EQ_BAND]    = {"eq_band",    DEF_EQ_BAND_PSI, 0, 2000, "psi, ssv_auto: |rail-chamber| counted as equal"},
    [P_EQ_ARM]     = {"eq_arm",     DEF_EQ_ARM_PSI, 0, 5000, "psi, ssv_auto: difference needed before it can trigger"},
    [P_EQ_MIN]     = {"eq_min",     DEF_EQ_MIN_MS, 0, 1000, "ms, ssv_auto: wait after switching before watching"},
    [P_BYP_GAP]    = {"byp_gap",    DEF_BYP_GAP_MS, 0, 5000, "ms, SSV centre -> bypass open"},
    [P_PULLIN]     = {"pullin",     DEF_PULLIN_MS, 0, 10000, "ms at full duty before hold"},
    [P_HOLD]       = {"hold",       DEF_HOLD_PCT, 30, 100, "% hold duty (100 = full)"},
    [P_FAST_OFF]   = {"fast_off",   DEF_FAST_OFF_MS, 0, FAST_OFF_MAX_MS, "ms reverse pulse at switch-off (0 = off)"},
    [P_EVENT_US]   = {"event_us",   DEF_EVENT_PULSE_US, 1, 10000, "us, EVENT pulse width"},
    [P_SSV_SWAP]   = {"ssv_swap",   DEF_SSV_SWAP, 0, 1, "0: rail A->SSV a, rail B->SSV b; 1: swapped"},
    [P_DWELL]      = {"dwell",      DEF_DWELL_MS, 10, 600000, "ms, cycle: bypass open -> next switch"},
    [P_CYCLES]     = {"cycles",     DEF_CYCLE_N, 1, MAX_CYCLE_N, "cycle: switches when not given"},
    [P_P_HZ]       = {"p_hz",       DEF_P_HZ, 10, 5000, "Hz, pressure logging rate during sequences"},
    [P_P_POST]     = {"p_post",     DEF_P_POST_MS, 0, 10000, "ms, keep logging after a sequence ends"},
    [P_P_LOG]      = {"p_log",      1, 0, 1, "1: log pressure during sequences and print CSV"},
    [P_PRV_DUTY]   = {"prv_duty",   DEF_PRV_DUTY_PCT, 5, PRV_DUTY_LIMIT, "% PRV coil hold duty; max set by supply V"},
    [P_BYP_SWAP]   = {"byp_swap",   DEF_BYP_SWAP, 0, 1, "0: Pololu M1 opens the bypass, 1: M2 opens it"},
    [P_BYP_HOLD_CLOSED] = {"byp_hold_closed", DEF_BYP_HOLD_CLOSED, 0, 1, "1: energise the other coil while bypass closed"},
    [P_PRV_BOOST]  = {"prv_boost",  DEF_PRV_BOOST_MS, 0, PRV_BOOST_MAX_MS, "ms PRV switch-on boost at 100 % (0 = none)"},
};
#define PRM(i) (params[i].value)

// ---------------------------------------------------------------------------
// Low-level outputs
// ---------------------------------------------------------------------------
static uint16_t pwm_wrap;

static void pwm_pin_init(uint pin) {
    uint slice = pwm_gpio_to_slice_num(pin);
    pwm_config cfg = pwm_get_default_config();
    uint32_t sys = clock_get_hz(clk_sys);
    pwm_wrap = (uint16_t)(sys / PWM_FREQ_HZ - 1u);
    pwm_config_set_clkdiv_int(&cfg, 1);
    pwm_config_set_wrap(&cfg, pwm_wrap);
    pwm_init(slice, &cfg, false);
    pwm_set_gpio_level(pin, 0);
    pwm_set_enabled(slice, true);
    gpio_set_function(pin, GPIO_FUNC_PWM);
}

static void pwm_pct(uint pin, uint pct) {
    uint32_t level = pct >= 100 ? (uint32_t)pwm_wrap + 1u : ((uint32_t)pwm_wrap + 1u) * pct / 100u;
    pwm_set_gpio_level(pin, (uint16_t)(level > 0xFFFF ? 0xFFFF : level));
}

static void out_init(uint pin, bool level) {
    gpio_init(pin);
    gpio_put(pin, level);
    gpio_set_dir(pin, GPIO_OUT);
}

// ---------------------------------------------------------------------------
// Coil control
// ---------------------------------------------------------------------------
static bool dir_on_level(coil_id_t id) {
    bool inv = (id == COIL_PRV_B && PRV_B_DIR_INVERT) ||
               (id == COIL_BYP   && BYP_DIR_INVERT)   ||
               (id == COIL_BYP2  && BYP2_DIR_INVERT)  ||
               (id == COIL_SSV_A && SSV_A_DIR_INVERT) ||
               (id == COIL_SSV_B && SSV_B_DIR_INVERT);
    return inv ? !DIR_FWD_LEVEL : DIR_FWD_LEVEL;
}

// PRV is a Vickers KFDG4V-3 proportional valve used on/off: its coils (1.87 ohm,
// 2.7 A max) must not see the full supply for long. At switch-on it gets
// prv_boost ms at 100 % (at most once per PRV_BOOST_MIN_GAP_MS per coil), then
// prv_duty, which is clamped to PRV_DUTY_LIMIT. The fast-off pulse is clamped too.
static bool is_prv(coil_id_t id) { return id == COIL_PRV_A || id == COIL_PRV_B; }

static uint coil_duty(coil_id_t id, uint pct) {
    if (is_prv(id) && pct > (uint)PRM(P_PRV_DUTY)) pct = (uint)PRM(P_PRV_DUTY);
    return pct;
}

static void coil_set(coil_id_t id, bool on, uint64_t now) {
    coil_t *c = &coils[id];
    if (on) {
        c->fast_off = false;
        gpio_put(c->dir_pin, dir_on_level(id));
        c->on = true;
        c->holding = false;
        c->t_on_us = now;
        if (is_prv(id)) {
            bool boost = PRM(P_PRV_BOOST) > 0 &&
                         (c->t_boost_us == 0 || now - c->t_boost_us >= PRV_BOOST_MIN_GAP_MS * 1000ull);
            if (boost) c->t_boost_us = now;
            pwm_pct(c->pwm_pin, boost ? 100 : coil_duty(id, 100));
            c->holding = !boost;
        } else {
            pwm_pct(c->pwm_pin, 100);
        }
    } else {
        bool was_on = c->on;
        c->on = false;
        c->holding = false;
        if (was_on && PRM(P_FAST_OFF) > 0) {
            // Drive reverse voltage briefly to collapse the coil current faster.
            gpio_put(c->dir_pin, !dir_on_level(id));
            pwm_pct(c->pwm_pin, coil_duty(id, 100));
            c->fast_off = true;
            c->t_fast_off_end_us = now + (uint64_t)PRM(P_FAST_OFF) * 1000u;
        } else if (!c->fast_off) {
            pwm_pct(c->pwm_pin, 0);
            gpio_put(c->dir_pin, DIR_FWD_LEVEL);
        }
    }
}

static void coil_force_off(coil_id_t id) {
    coil_t *c = &coils[id];
    pwm_pct(c->pwm_pin, 0);
    gpio_put(c->dir_pin, DIR_FWD_LEVEL);
    c->on = c->holding = c->fast_off = false;
}

static void coils_service(uint64_t now) {
    for (int i = 0; i < NUM_COILS; i++) {
        coil_t *c = &coils[i];
        if (c->fast_off && now >= c->t_fast_off_end_us) {
            pwm_pct(c->pwm_pin, 0);
            gpio_put(c->dir_pin, DIR_FWD_LEVEL);
            c->fast_off = false;
        }
        if (is_prv((coil_id_t)i)) {           // end of the PRV boost -> prv_duty
            if (c->on && !c->holding && now - c->t_on_us >= (uint64_t)PRM(P_PRV_BOOST) * 1000u) {
                pwm_pct(c->pwm_pin, coil_duty((coil_id_t)i, 100));
                c->holding = true;
            }
            continue;
        }
        if (c->on && !c->holding && PRM(P_HOLD) < 100 &&
            now - c->t_on_us >= (uint64_t)PRM(P_PULLIN) * 1000u) {
            pwm_pct(c->pwm_pin, (uint)PRM(P_HOLD));
            c->holding = true;
        }
    }
}

// ---------------------------------------------------------------------------
// Valve state (with interlocks: never both coils of one valve on)
// ---------------------------------------------------------------------------
typedef enum { POS_OFF = 0, POS_A, POS_B } pos_t;
static const char *pos_name(pos_t p) { return p == POS_A ? "A" : p == POS_B ? "B" : "centre/off"; }

static pos_t prv_pos(void) {
    return coils[COIL_PRV_A].on ? POS_A : coils[COIL_PRV_B].on ? POS_B : POS_OFF;
}
static pos_t ssv_pos(void) {
    return coils[COIL_SSV_A].on ? POS_A : coils[COIL_SSV_B].on ? POS_B : POS_OFF;
}

static coil_id_t byp_open_coil(void)  { return PRM(P_BYP_SWAP) ? COIL_BYP2 : COIL_BYP; }
static coil_id_t byp_close_coil(void) { return PRM(P_BYP_SWAP) ? COIL_BYP : COIL_BYP2; }
static bool byp_open_now(void) { return coils[byp_open_coil()].on; }
static const char *byp_state_name(void) {
    static char buf[48];
    snprintf(buf, sizeof buf, "%s (M1 %s, M2 %s)", byp_open_now() ? "OPEN" : "CLOSED",
             coils[COIL_BYP].on ? "on" : "off", coils[COIL_BYP2].on ? "on" : "off");
    return buf;
}

// ---------------------------------------------------------------------------
// Pressure
// ---------------------------------------------------------------------------
typedef struct { uint32_t t_us; uint16_t rail, chamber; } psample_t;   // sums of P_OVERSAMPLE reads

static psample_t plog_buf[P_LOG_MAX_SAMPLES];
static volatile uint32_t plog_n;
static volatile bool plog_running;
static bool plog_overflow;
static uint64_t plog_t0, plog_stop_at;
static repeating_timer_t plog_timer;
static float p_off_rail = P_RAIL_OFFSET, p_off_chamber = P_CHAMBER_OFFSET;

static uint16_t adc_sum(uint ch, int n) {
    adc_select_input(ch);
    uint32_t sum = 0;
    for (int i = 0; i < n; i++) sum += adc_read();
    return (uint16_t)(sum > 0xFFFF ? 0xFFFF : sum);
}

static float sum_to_v(uint32_t sum, int n) { return (float)sum * ADC_VREF_V / 4095.0f / (float)n; }
static float rail_psi(float v) { return v * P_RAIL_SCALE + p_off_rail; }
static float chamber_psi(float v) { return v * P_CHAMBER_SCALE + p_off_chamber; }

static bool plog_tick(repeating_timer_t *rt) {
    (void)rt;
    uint32_t n = plog_n;
    if (n >= P_LOG_MAX_SAMPLES) { plog_overflow = true; return true; }
    uint64_t now = time_us_64();
    uint16_t r = adc_sum(ADC_CH_RAIL, P_OVERSAMPLE);
    uint16_t c = adc_sum(ADC_CH_CHAMBER, P_OVERSAMPLE);
    plog_buf[n] = (psample_t){(uint32_t)(now - plog_t0), r, c};
    plog_n = n + 1;
    return true;
}

static void plog_start(uint64_t t0) {
    if (plog_running) { cancel_repeating_timer(&plog_timer); plog_running = false; }
    if (!PRM(P_P_LOG)) return;
    plog_n = 0;
    plog_overflow = false;
    plog_t0 = t0;
    plog_stop_at = UINT64_MAX;
    plog_running = true;
    plog_tick(NULL);                                   // sample at t = 0
    add_repeating_timer_us(-(int64_t)(1000000 / PRM(P_P_HZ)), plog_tick, NULL, &plog_timer);
}

// Called when the sequence ends: keep sampling for p_post, then dump.
static void plog_end_after(uint64_t now, uint32_t post_ms) {
    if (plog_running) plog_stop_at = now + (uint64_t)post_ms * 1000u;
}

static void plog_dump(const char *name) {
    cancel_repeating_timer(&plog_timer);
    plog_running = false;
    uint32_t n = plog_n;
    printf("\nCSV_BEGIN %s, %ld Hz, %lu samples%s\n", name, (long)PRM(P_P_HZ), (unsigned long)n,
           plog_overflow ? " (buffer full, log truncated)" : "");
    printf("t_us,rail_psi,chamber_psi\n");
    for (uint32_t i = 0; i < n; i++) {
        psample_t *p = &plog_buf[i];
        printf("%lu,%.1f,%.1f\n", (unsigned long)p->t_us,
               rail_psi(sum_to_v(p->rail, P_OVERSAMPLE)),
               chamber_psi(sum_to_v(p->chamber, P_OVERSAMPLE)));
        if ((i & 63) == 0) watchdog_update();
    }
    printf("CSV_END\n> ");
}

static void pressure_now(float *vr, float *vc) {
    *vr = sum_to_v(adc_sum(ADC_CH_RAIL, 64), 64);
    *vc = sum_to_v(adc_sum(ADC_CH_CHAMBER, 64), 64);
}

static void print_pressure(void) {
    float vr, vc;
    uint32_t n = plog_n;
    if (plog_running && n > 0) {      // ADC belongs to the logger: show its latest sample
        vr = sum_to_v(plog_buf[n - 1].rail, P_OVERSAMPLE);
        vc = sum_to_v(plog_buf[n - 1].chamber, P_OVERSAMPLE);
    } else {
        pressure_now(&vr, &vc);
    }
    printf("rail %8.1f psi (%.3f V)   chamber %8.1f psi (%.3f V)\n",
           rail_psi(vr), vr, chamber_psi(vc), vc);
}

// ---------------------------------------------------------------------------
// Sequencer
// ---------------------------------------------------------------------------
#define MAX_STEPS (12 * MAX_CYCLE_N + 16)
#define STEP_END   (-1)   // end marker
#define STEP_EQ    (-2)   // ssv_auto: wait until chamber = rail (aux_us = backstop time)
#define MAX_LOG   MAX_STEPS

typedef struct {
    int64_t t_us;       // offset from sequence start
    int8_t coil;        // coil_id_t, STEP_END or STEP_EQ
    bool on;
    uint8_t tag;        // switch number within a cycle (0 = setup / single)
    int64_t aux_us;     // STEP_EQ: backstop time
} step_t;

typedef struct {
    int64_t t_us;
    int8_t coil;
    bool on;
    uint8_t tag;
} log_t;

static struct {
    bool active;
    char name[24];
    step_t steps[MAX_STEPS];
    int n, idx;
    uint64_t t0;
    log_t log[MAX_LOG];
    int nlog;
    uint64_t shift;     // time saved by early ssv_auto triggers (later steps move up)
    bool waiting;
} seq;

static uint64_t event_clear_at;
static bool event_high;

static void event_pulse(uint64_t now) {
    gpio_put(PIN_EVENT, 1);
    event_high = true;
    event_clear_at = now + (uint64_t)PRM(P_EVENT_US);
}

static uint8_t seq_tag;

static void seq_add(int64_t t_ms, int coil, bool on) {
    if (seq.n >= MAX_STEPS) return;
    seq.steps[seq.n++] = (step_t){t_ms * 1000, (int8_t)coil, on, seq_tag, 0};
}

static int cmp_step(const void *a, const void *b) {
    const step_t *x = a, *y = b;
    if (x->t_us != y->t_us) return x->t_us < y->t_us ? -1 : 1;
    if (x->tag != y->tag) return (int)x->tag - (int)y->tag;
    // At equal times, "off" before "on" so interlocks never overlap.
    if (x->on != y->on) return (int)x->on - (int)y->on;
    return (int)x->coil - (int)y->coil;   // e.g. SSV centres before the bypass opens
}

static bool seq_plog;   // log pressure for this sequence (switch/direct/cycle only)

static void seq_begin(const char *name) {
    seq_plog = false;
    memset(&seq, 0, sizeof seq);
    strncpy(seq.name, name, sizeof seq.name - 1);
    seq_tag = 0;
}

static void seq_start(void) {
    // Shift so the earliest step is at t = 0 (negative bypass skew).
    int64_t tmin = 0;
    for (int i = 0; i < seq.n; i++)
        if (seq.steps[i].t_us < tmin) tmin = seq.steps[i].t_us;
    for (int i = 0; i < seq.n; i++) {
        seq.steps[i].t_us -= tmin;
        seq.steps[i].aux_us -= (seq.steps[i].coil == STEP_EQ) ? tmin : 0;
    }
    qsort(seq.steps, seq.n, sizeof(step_t), cmp_step);
    seq.idx = 0;
    seq.nlog = 0;
    seq.active = true;
    seq.t0 = time_us_64();
    gpio_put(PIN_SYNC, 1);
    if (seq_plog) plog_start(seq.t0);
    gpio_put(PIN_LED, 1);
}

static void seq_print_log(bool aborted) {
    printf("\n[%s] %s. Times are from SYNC rising edge:\n", seq.name, aborted ? "ABORTED" : "done");
    for (int i = 0; i < seq.nlog; i++) {
        if (seq.log[i].coil == STEP_END) continue;
        if (seq.log[i].tag)
            printf("  #%-2u ", seq.log[i].tag);
        else
            printf("      ");
        if (seq.log[i].coil == STEP_EQ)
            printf("t = %10lld us  EQ     %s\n", (long long)seq.log[i].t_us,
                   seq.log[i].on ? "trigger (chamber = rail)" : "backstop (motor time)");
        else
            printf("t = %10lld us  %-6s %s\n", (long long)seq.log[i].t_us,
                   coils[seq.log[i].coil].name, seq.log[i].on ? "ON" : "off");
    }
    printf("State: PRV %s, SSV %s, bypass %s\n> ", pos_name(prv_pos()), pos_name(ssv_pos()),
           byp_state_name());
}

// ssv_auto detector: dP = rail - chamber. Arms once |dP| > eq_arm, then fires when
// dP predicted eq_lead ms ahead (from its slope) is inside eq_band or has changed sign.
#define EQ_HIST 8
static struct {
    bool armed; int sign; uint32_t last_n;
    float dp[EQ_HIST]; uint64_t t[EQ_HIST]; int k, cnt;
} eq;

static void eq_reset(void) { memset(&eq, 0, sizeof eq); eq.last_n = UINT32_MAX; }

static bool eq_check(uint64_t now) {
    float vr, vc;
    uint32_t n = plog_n;
    if (plog_running) {                       // use the logger's newest sample
        if (n == 0 || n == eq.last_n) return false;
        eq.last_n = n;
        vr = sum_to_v(plog_buf[n - 1].rail, P_OVERSAMPLE);
        vc = sum_to_v(plog_buf[n - 1].chamber, P_OVERSAMPLE);
        now = plog_t0 + plog_buf[n - 1].t_us;
    } else {
        vr = sum_to_v(adc_sum(ADC_CH_RAIL, 8), 8);
        vc = sum_to_v(adc_sum(ADC_CH_CHAMBER, 8), 8);
    }
    float dp = rail_psi(vr) - chamber_psi(vc);
    eq.dp[eq.k] = dp; eq.t[eq.k] = now; eq.k = (eq.k + 1) % EQ_HIST;
    if (eq.cnt < EQ_HIST) eq.cnt++;
    if (!eq.armed) {
        if (fabsf(dp) > (float)PRM(P_EQ_ARM)) { eq.armed = true; eq.sign = dp > 0 ? 1 : -1; }
        return false;
    }
    float pred = dp;
    if (eq.cnt == EQ_HIST) {                  // slope over the history window
        int old = eq.k;                       // oldest entry
        float dt = (float)(now - eq.t[old]) * 1e-6f;
        if (dt > 0) pred = dp + (dp - eq.dp[old]) / dt * (float)PRM(P_EQ_LEAD) * 1e-3f;
    }
    return fabsf(pred) < (float)PRM(P_EQ_BAND) || pred * (float)eq.sign < 0;
}

static void seq_log(uint64_t t, const step_t *s, bool on) {
    if (seq.nlog < MAX_LOG)
        seq.log[seq.nlog++] = (log_t){(int64_t)(t - seq.t0), s->coil, on, s->tag};
}

static void seq_service(uint64_t now) {
    if (!seq.active) return;
    while (seq.idx < seq.n) {
        step_t *s = &seq.steps[seq.idx];
        if (now < seq.t0 + (uint64_t)s->t_us - seq.shift) break;
        uint64_t t = time_us_64();
        if (s->coil == STEP_EQ) {
            if (!seq.waiting) { seq.waiting = true; eq_reset(); }
            uint64_t back = seq.t0 + (uint64_t)s->aux_us - seq.shift;
            if (t >= back) {                         // backstop reached
                seq.waiting = false; seq.idx++;
                seq_log(t, s, false);
                continue;
            }
            if (eq_check(t)) {                       // equal: pull later steps forward
                seq.shift += back - t;
                seq.waiting = false; seq.idx++;
                seq_log(t, s, true);
                event_pulse(t);
                continue;
            }
            break;
        }
        seq.idx++;
        if (s->coil >= 0) {
            coil_set((coil_id_t)s->coil, s->on, t);
            event_pulse(t);
        }
        seq_log(t, s, s->on);
    }
    if (seq.idx >= seq.n) {
        seq.active = false;
        gpio_put(PIN_SYNC, 0);
        gpio_put(PIN_LED, 0);
        seq_print_log(false);
        plog_end_after(time_us_64(), (uint32_t)PRM(P_P_POST));
    }
}

static void all_off(const char *why) {
    bool was_active = seq.active;
    seq.active = false;
    for (int i = 0; i < NUM_COILS; i++) coil_force_off((coil_id_t)i);
    gpio_put(PIN_SYNC, 0);
    gpio_put(PIN_LED, 0);
    if (was_active) seq_print_log(true);
    if (plog_running) plog_end_after(time_us_64(), 0);
    printf("\nALL VALVES OFF (%s)\n> ", why);
}

// Queue the coil changes to move a 2-coil valve to `target`.
static void queue_two_coil(coil_id_t ca, coil_id_t cb, pos_t cur, pos_t target,
                           int64_t t_ms, int64_t dead_ms) {
    if (cur == target) return;
    if (cur == POS_A) seq_add(t_ms, ca, false);
    if (cur == POS_B) seq_add(t_ms, cb, false);
    int64_t t_on = (cur == POS_OFF) ? t_ms : t_ms + dead_ms;
    if (target == POS_A) seq_add(t_on, ca, true);
    if (target == POS_B) seq_add(t_on, cb, true);
}

static bool busy(void) {
    if (seq.active) { printf("Busy: a sequence is running (\"stop\" to abort)\n"); return true; }
    if (plog_running) { printf("Busy: pressure log still recording (p_post), try again\n"); return true; }
    return false;
}

// Planned valve state while steps are queued.
typedef struct { pos_t prv, ssv; bool byp_open, byp_close_on; } plan_t;

static plan_t plan_now(void) {
    return (plan_t){prv_pos(), ssv_pos(), byp_open_now(), coils[byp_close_coil()].on};
}

// Queue the bypass to open or close. At equal times "off" runs before "on",
// so the two Pololu channels are never on together.
static void seq_byp(plan_t *p, int64_t t, bool open) {
    coil_id_t co = byp_open_coil(), cc = byp_close_coil();
    if (open) {
        if (p->byp_close_on) seq_add(t, cc, false);
        if (!p->byp_open) seq_add(t, co, true);
        p->byp_open = true;
        p->byp_close_on = false;
    } else {
        if (p->byp_open) seq_add(t, co, false);
        if (PRM(P_BYP_HOLD_CLOSED) && !p->byp_close_on) { seq_add(t, cc, true); p->byp_close_on = true; }
        p->byp_open = false;
    }
}

// True if closing the bypass would change anything (open, or hold coil not yet on).
static bool byp_needs_close(const plan_t *p) {
    return p->byp_open || (PRM(P_BYP_HOLD_CLOSED) && !p->byp_close_on);
}

static pos_t ssv_for_rail(pos_t rail) {
    return ((rail == POS_A) ^ (PRM(P_SSV_SWAP) != 0)) ? POS_A : POS_B;
}

// SSV centred + bypass open, then PRV to `rail`. Returns the time of the last step.
static int64_t queue_direct(plan_t *p, int64_t t, pos_t rail) {
    if (p->ssv != POS_OFF) {
        queue_two_coil(COIL_SSV_A, COIL_SSV_B, p->ssv, POS_OFF, t, 0);
        p->ssv = POS_OFF;
        t += PRM(P_BYP_GAP);
    }
    if (!p->byp_open || p->byp_close_on) seq_byp(p, t, true);
    if (p->prv != rail) {
        queue_two_coil(COIL_PRV_A, COIL_PRV_B, p->prv, rail, t, PRM(P_PRV_DEAD));
        if (p->prv != POS_OFF) t += PRM(P_PRV_DEAD);
        p->prv = rail;
    }
    return t;
}

// Soft switch to `rail`: bypass closed, SSV shift, PRV, SSV centre, bypass open.
// Returns the time of the last step (bypass open).
static int64_t queue_soft(plan_t *p, int64_t t, pos_t rail) {
    if (byp_needs_close(p)) { seq_byp(p, t, false); t += PRM(P_BYP_LEAD); }
    pos_t st = ssv_for_rail(rail);
    int64_t off = PRM(P_SSV_TO_PRV);                 // negative: PRV before SSV
    int64_t t_ssv = off >= 0 ? t : t - off;
    int64_t t_prv = off >= 0 ? t + off : t;
    queue_two_coil(COIL_SSV_A, COIL_SSV_B, p->ssv, st, t_ssv, 0);
    p->ssv = st;
    queue_two_coil(COIL_PRV_A, COIL_PRV_B, p->prv, rail, t_prv, PRM(P_PRV_DEAD));
    if (p->prv != POS_OFF) t_prv += PRM(P_PRV_DEAD);
    p->prv = rail;
    t = t_ssv > t_prv ? t_ssv : t_prv;               // both switched
    int64_t t_back = t + PRM(P_MOTOR);
    if (PRM(P_SSV_AUTO) && PRM(P_MOTOR) > PRM(P_EQ_MIN)) {
        seq_add(t + PRM(P_EQ_MIN), STEP_EQ, false);
        seq.steps[seq.n - 1].aux_us = t_back * 1000;
    }
    t = t_back;
    queue_two_coil(COIL_SSV_A, COIL_SSV_B, st, POS_OFF, t, 0);
    p->ssv = POS_OFF;
    t += PRM(P_BYP_GAP);
    seq_byp(p, t, true);
    return t;
}


static void do_soft_switch(pos_t rail) {
    if (busy()) return;
    plan_t p = plan_now();
    if (p.prv == rail) { printf("Already on rail %s\n", pos_name(rail)); return; }
    seq_begin(rail == POS_A ? "soft switch -> A" : "soft switch -> B");
    int64_t t = queue_soft(&p, 0, rail);
    seq_add(t, -1, false);   // end marker keeps SYNC high until the last step
    seq_plog = true;
    seq_start();
}

// Cycle: direct to `start`, then n alternating soft switches, then PRV centre
// with SSV and bypass off.
static void do_cycle(pos_t start, int n) {
    if (busy()) return;
    seq_begin(start == POS_A ? "cycle from A" : "cycle from B");
    int64_t dwell = PRM(P_DWELL);
    plan_t p = plan_now();
    int64_t t = 0;
    if (p.prv != start || p.ssv != POS_OFF || !p.byp_open || p.byp_close_on)
        t = queue_direct(&p, 0, start) + dwell;
    pos_t rail = start;
    for (int k = 1; k <= n; k++) {
        seq_tag = (uint8_t)k;
        rail = (rail == POS_A) ? POS_B : POS_A;
        t = queue_soft(&p, t, rail) + dwell;
    }
    seq_tag = 0;
    queue_two_coil(COIL_PRV_A, COIL_PRV_B, p.prv, POS_OFF, t, 0);
    queue_two_coil(COIL_SSV_A, COIL_SSV_B, p.ssv, POS_OFF, t, 0);
    if (p.byp_open) seq_add(t, byp_open_coil(), false);            // all coils off
    if (p.byp_close_on) seq_add(t, byp_close_coil(), false);
    seq_add(t, -1, false);
    printf("Cycle: start rail %s, %d switches, dwell %ld ms, about %.1f s total\n",
           pos_name(start), n, (long)dwell, (double)t / 1000.0);
    seq_plog = true;
    seq_start();
}

// Direct (throttled) switch: SSV centred, bypass open, then the PRV.
static void do_direct_switch(pos_t rail) {
    if (busy()) return;
    plan_t p = plan_now();
    if (p.prv == rail) { printf("Already on rail %s\n", pos_name(rail)); return; }
    seq_begin(rail == POS_A ? "direct switch -> A" : "direct switch -> B");
    int64_t t = queue_direct(&p, 0, rail);
    seq_add(t, -1, false);
    seq_plog = true;
    seq_start();
}

static void do_single_valve(const char *name, coil_id_t ca, coil_id_t cb, pos_t target) {
    if (busy()) return;
    pos_t cur = coils[ca].on ? POS_A : coils[cb].on ? POS_B : POS_OFF;
    seq_begin(name);
    int64_t t = 0;
    plan_t p = plan_now();
    if (ca == COIL_SSV_A && target != POS_OFF && byp_needs_close(&p)) {
        seq_byp(&p, 0, false);                // interlock: close bypass before SSV shifts
        t = PRM(P_BYP_LEAD);
    }
    queue_two_coil(ca, cb, cur, target, t, cb == COIL_PRV_B ? PRM(P_PRV_DEAD) : 0);
    seq_add(t, -1, false);
    seq_start();
}

static void do_bypass(bool open) {
    if (busy()) return;
    seq_begin(open ? "bypass open" : "bypass closed");
    int64_t t = 0;
    pos_t ssv = ssv_pos();
    if (open && ssv != POS_OFF) {             // interlock: SSV to centre first
        queue_two_coil(COIL_SSV_A, COIL_SSV_B, ssv, POS_OFF, 0, 0);
        t = PRM(P_BYP_GAP);
    }
    plan_t p = plan_now();
    seq_byp(&p, t, open);
    seq_add(t, -1, false);
    seq_start();
}

// Test: drive one Pololu channel by hand (the other is switched off first).
static void do_pololu_raw(int ch) {   // 0 = both off, 1 = M1, 2 = M2
    if (busy()) return;
    if (ch && ssv_pos() != POS_OFF) { printf("Centre the SSV first (ssv off)\n"); return; }
    seq_begin(ch == 1 ? "pololu m1" : ch == 2 ? "pololu m2" : "pololu off");
    if (ch != 1 && coils[COIL_BYP].on) seq_add(0, COIL_BYP, false);
    if (ch != 2 && coils[COIL_BYP2].on) seq_add(0, COIL_BYP2, false);
    if (ch == 1) seq_add(0, COIL_BYP, true);
    if (ch == 2) seq_add(0, COIL_BYP2, true);
    seq_add(0, -1, false);
    seq_start();
}

// ---------------------------------------------------------------------------
// Commands
// ---------------------------------------------------------------------------
static void print_help(void) {
    printf(
        "\nSoft-switch valve controller (Pico 2)\n"
        "  switch a|b    soft switch to rail a|b: bypass closed, SSV shift, PRV,\n"
        "                (motor) SSV centre, bypass open\n"
        "  direct a|b    throttled baseline: SSV centre + bypass open, then PRV to rail a|b\n"
        "  cycle a|b [n] PRV to rail a|b, n alternating soft switches (default 'cycles'),\n"
        "                spaced by 'dwell', then PRV centre, all coils off\n"
        "  restore       SSV centre + bypass open (stay on current rail)\n"
        "  rail a|b|off  PRV only\n"
        "  ssv a|b|off   SSV only\n"
        "  bypass open|closed  bypass flow path (open centres the SSV first;\n"
        "                closed = coil energised)\n"
        "  pololu m1|m2|off  test: energise one bypass coil by hand (SSV must be centred)\n"
        "  stop          all valves off now (also: STOP button)\n"
        "  (ssv_auto 1: each switch centres the SSV when chamber = rail, 'motor' is the backstop)\n"
        "  status        show valve states and parameters\n"
        "  p             print rail and chamber pressure\n"
        "  watch         toggle a 5 Hz pressure printout\n"
        "  zero          take the present readings as 0 psi (vent both first)\n"
        "  set <name> <value>   change a parameter (until reset)\n"
        "  TRIGGER button = soft switch to the other rail\n");
}

static void print_status(void) {
    printf("\nPRV coils: %.2f ohm, %.1f A max, %.1f V supply -> duty limit %d %% (%.2f A cold at prv_duty)\n",
           (double)PRV_COIL_OHM, (double)PRV_COIL_MAX_A, (double)COIL_SUPPLY_V, PRV_DUTY_LIMIT,
           (double)(PRM(P_PRV_DUTY) / 100.0f * COIL_SUPPLY_V / PRV_COIL_OHM));
    printf("PRV rail %s | SSV %s | bypass %s | Pololu FLT %s\n", pos_name(prv_pos()),
           pos_name(ssv_pos()), byp_state_name(),
           gpio_get(PIN_BYP_FLT) && gpio_get(PIN_BYP2_FLT) ? "ok" : "FAULT");
    for (int i = 0; i < NUM_PARAMS; i++)
        printf("  %-11s = %-7ld %s\n", params[i].name, (long)params[i].value, params[i].help);
}

static pos_t parse_pos(const char *s, bool *ok) {
    *ok = true;
    if (!strcmp(s, "a")) return POS_A;
    if (!strcmp(s, "b")) return POS_B;
    if (!strcmp(s, "off") || !strcmp(s, "0") || !strcmp(s, "centre") || !strcmp(s, "center")) return POS_OFF;
    *ok = false;
    return POS_OFF;
}

static bool watch_on;

static void handle_line(char *line) {
    for (char *p = line; *p; p++) *p = (char)tolower((unsigned char)*p);
    char *cmd = strtok(line, " \t");
    char *a1 = strtok(NULL, " \t");
    char *a2 = strtok(NULL, " \t");
    if (!cmd) { printf("> "); return; }
    bool ok = true;
    pos_t pos = a1 ? parse_pos(a1, &ok) : POS_OFF;

    if (!strcmp(cmd, "help") || !strcmp(cmd, "?")) print_help();
    else if (!strcmp(cmd, "status")) print_status();
    else if (!strcmp(cmd, "p") || !strcmp(cmd, "pressure")) print_pressure();
    else if (!strcmp(cmd, "watch")) {
        watch_on = !watch_on;
        printf("watch %s\n", watch_on ? "on (type watch again to stop)" : "off");
    }
    else if (!strcmp(cmd, "zero") && plog_running) printf("Busy: pressure log recording\n");
    else if (!strcmp(cmd, "zero")) {
        float vr, vc;
        pressure_now(&vr, &vc);
        p_off_rail = -vr * P_RAIL_SCALE;
        p_off_chamber = -vc * P_CHAMBER_SCALE;
        printf("Zeroed: offsets rail %.1f psi, chamber %.1f psi (until reset)\n", p_off_rail, p_off_chamber);
    }
    else if (!strcmp(cmd, "stop") || !strcmp(cmd, "off")) { all_off("command"); return; }
    else if (!strcmp(cmd, "switch") && a1 && ok && pos != POS_OFF) { do_soft_switch(pos); return; }
    else if (!strcmp(cmd, "direct") && a1 && ok && pos != POS_OFF) { do_direct_switch(pos); return; }
    else if (!strcmp(cmd, "cycle") && a1 && ok && pos != POS_OFF) {
        long n = PRM(P_CYCLES);
        if (a2) {
            char *end;
            n = strtol(a2, &end, 10);
            if (*end || n < 1 || n > MAX_CYCLE_N) {
                printf("n must be 1..%d\n> ", MAX_CYCLE_N);
                return;
            }
        }
        do_cycle(pos, (int)n);
        return;
    }
    else if (!strcmp(cmd, "rail") && a1 && ok) { do_single_valve("rail", COIL_PRV_A, COIL_PRV_B, pos); return; }
    else if (!strcmp(cmd, "ssv") && a1 && ok) { do_single_valve("ssv", COIL_SSV_A, COIL_SSV_B, pos); return; }
    else if (!strcmp(cmd, "pololu") && a1 && (!strcmp(a1, "m1") || !strcmp(a1, "m2") || !strcmp(a1, "off"))) {
        do_pololu_raw(!strcmp(a1, "m1") ? 1 : !strcmp(a1, "m2") ? 2 : 0); return;
    }
    else if (!strcmp(cmd, "bypass") && a1 && (!strcmp(a1, "open") || !strcmp(a1, "closed") ||
                                              !strcmp(a1, "close"))) {
        do_bypass(!strcmp(a1, "open")); return;
    }
    else if (!strcmp(cmd, "restore")) {
        if (busy()) { printf("> "); return; }
        seq_begin("restore");
        plan_t p = plan_now();
        int64_t t = queue_direct(&p, 0, p.prv);
        seq_add(t, -1, false);
        seq_start();
        return;
    }
    else if (!strcmp(cmd, "set") && a1 && a2) {
        int i;
        for (i = 0; i < NUM_PARAMS; i++) if (!strcmp(a1, params[i].name)) break;
        if (i == NUM_PARAMS) printf("Unknown parameter '%s' (see status)\n", a1);
        else if (seq.active) printf("Busy: wait for the sequence to finish\n");
        else if ((i == P_BYP_SWAP || i == P_BYP_HOLD_CLOSED) && (coils[COIL_BYP].on || coils[COIL_BYP2].on))
            printf("Switch both bypass coils off first (pololu off)\n");
        else {
            char *end;
            long v = strtol(a2, &end, 10);
            if (*end || v < params[i].min || v > params[i].max)
                printf("%s must be an integer %ld..%ld\n", a1, (long)params[i].min, (long)params[i].max);
            else {
                params[i].value = (int32_t)v;
                printf("%s = %ld\n", a1, v);
                if (i == P_PRV_DUTY)
                    for (int k = COIL_PRV_A; k <= COIL_PRV_B; k++)
                        if (coils[k].on && coils[k].holding) pwm_pct(coils[k].pwm_pin, coil_duty((coil_id_t)k, 100));
            }
        }
    }
    else printf("Unknown or incomplete command. Type help\n");
    printf("> ");
}

// ---------------------------------------------------------------------------
// Buttons (active low, polled with debounce)
// ---------------------------------------------------------------------------
typedef struct { uint pin; bool stable; bool last_raw; uint64_t t_change; } button_t;

static bool button_pressed(button_t *b, uint64_t now) {
    bool raw = gpio_get(b->pin);
    if (raw != b->last_raw) { b->last_raw = raw; b->t_change = now; }
    if (raw != b->stable && now - b->t_change > 20000) {
        b->stable = raw;
        return !raw;    // falling edge = press
    }
    return false;
}

// ---------------------------------------------------------------------------
int main(void) {
    // Outputs first, all coils off, before anything else.
    for (int i = 0; i < NUM_COILS; i++) {
        out_init(coils[i].dir_pin, DIR_FWD_LEVEL);
        pwm_pin_init(coils[i].pwm_pin);
    }
    out_init(PIN_BYP_SLP, 1);           // keep Pololu awake (PWM low = brake)
    out_init(PIN_BYP2_SLP, 1);
    out_init(PIN_SYNC, 0);
    out_init(PIN_EVENT, 0);
    out_init(PIN_LED, 0);
    gpio_init(PIN_BYP_FLT);     gpio_pull_up(PIN_BYP_FLT);
    gpio_init(PIN_BYP2_FLT);    gpio_pull_up(PIN_BYP2_FLT);
    gpio_init(PIN_BTN_TRIGGER); gpio_pull_up(PIN_BTN_TRIGGER);
    gpio_init(PIN_BTN_STOP);    gpio_pull_up(PIN_BTN_STOP);

    adc_init();
    adc_gpio_init(PIN_P_RAIL);
    adc_gpio_init(PIN_P_CHAMBER);

    stdio_init_all();
    bool wd_reset = watchdog_caused_reboot();
    watchdog_enable(WATCHDOG_MS, true);

    button_t btn_trig = {PIN_BTN_TRIGGER, true, true, 0};
    button_t btn_stop = {PIN_BTN_STOP, true, true, 0};
    bool flt_prev = true;
    char line[80];
    size_t len = 0;
    uint64_t t_banner = time_us_64() + 2000000;   // give the host time to open the port
    bool banner_done = false;
    uint64_t t_watch = 0;
    uint64_t t_blink = 0;

    while (true) {
        watchdog_update();
        uint64_t now = time_us_64();

        if (plog_running && now >= plog_stop_at) plog_dump(seq.name);
        if (watch_on && !seq.active && !plog_running && now >= t_watch) {
            print_pressure();
            t_watch = now + 200000;
        }

        seq_service(now);
        coils_service(now);
        if (event_high && now >= event_clear_at) { gpio_put(PIN_EVENT, 0); event_high = false; }

        // Pololu fault -> everything off
        bool flt = gpio_get(PIN_BYP_FLT) && gpio_get(PIN_BYP2_FLT);
        if (!flt && flt_prev) all_off("Pololu FLT asserted");
        flt_prev = flt;

        if (button_pressed(&btn_stop, now)) all_off("STOP button");
        if (button_pressed(&btn_trig, now)) {
            pos_t cur = prv_pos();
            if (cur == POS_OFF) printf("\nTRIGGER ignored: select a rail first (rail a|b)\n> ");
            else do_soft_switch(cur == POS_A ? POS_B : POS_A);
        }

        // USB serial, non-blocking
        int ch = getchar_timeout_us(0);
        if (ch >= 0) {
            if (ch == '\r' || ch == '\n') {
                if (len) { line[len] = 0; handle_line(line); len = 0; }
            } else if (len < sizeof line - 1 && ch >= 32 && ch < 127) {
                line[len++] = (char)ch;
            }
        }

        if (!banner_done && now >= t_banner) {
            banner_done = true;
            if (wd_reset) printf("\n*** Restarted by watchdog: all valves were switched off ***\n");
            print_help();
            print_status();
            printf("> ");
        }

        // Idle heartbeat on the LED (solid while a sequence runs)
        if (!seq.active && now >= t_blink) {
            gpio_put(PIN_LED, 1);
            busy_wait_us(2000);
            gpio_put(PIN_LED, 0);
            t_blink = now + 1000000;
        }
    }
}
