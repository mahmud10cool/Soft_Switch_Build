
#include <ctype.h>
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

// ---------------------------------------------------------------------------
// Coils
// ---------------------------------------------------------------------------
typedef enum { COIL_PRV_A, COIL_PRV_B, COIL_SSV_A, COIL_SSV_B, COIL_BYP, NUM_COILS } coil_id_t;

typedef struct {
    const char *name;
    uint pwm_pin;
    uint dir_pin;
    bool on;
    bool holding;           // dropped to hold duty
    bool fast_off;          // reverse pulse in progress
    uint64_t t_on_us;
    uint64_t t_fast_off_end_us;
} coil_t;

static coil_t coils[NUM_COILS] = {
    [COIL_PRV_A] = {"PRV_a", PIN_PRV_A_PWM, PIN_PRV_A_DIR},
    [COIL_PRV_B] = {"PRV_b", PIN_PRV_B_PWM, PIN_PRV_B_DIR},
    [COIL_SSV_A] = {"SSV_a", PIN_SSV_A_PWM, PIN_SSV_A_DIR},
    [COIL_SSV_B] = {"SSV_b", PIN_SSV_B_PWM, PIN_SSV_B_DIR},
    [COIL_BYP]   = {"BYP",   PIN_BYP_PWM,   PIN_BYP_DIR},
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

enum { P_BYP_LEAD, P_SSV_TO_PRV, P_PRV_DEAD, P_MOTOR, P_BYP_GAP, P_PULLIN, P_HOLD, P_FAST_OFF,
       P_EVENT_US, P_SSV_SWAP, P_DWELL, P_CYCLES, P_P_HZ, P_P_POST, P_P_LOG, P_PRV_DUTY, NUM_PARAMS };

static param_t params[NUM_PARAMS] = {
    [P_BYP_LEAD]   = {"byp_lead",   DEF_BYP_LEAD_MS, 0, 5000, "ms, bypass closed -> SSV shift"},
    [P_SSV_TO_PRV] = {"ssv_to_prv", DEF_SSV_TO_PRV_MS, 0, 60000, "ms, SSV shift -> PRV switch"},
    [P_PRV_DEAD]   = {"prv_dead",   DEF_PRV_DEAD_MS, 0, 5000, "ms, old PRV coil off -> new PRV coil on"},
    [P_MOTOR]      = {"motor",      DEF_MOTOR_MS, 0, 600000, "ms, PRV switch -> SSV centre (motor phase)"},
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
    [P_PRV_DUTY]   = {"prv_duty",   DEF_PRV_DUTY_PCT, 5, PRV_DUTY_LIMIT, "% PRV coil duty, always (no pull-in); max set by supply V"},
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
               (id == COIL_SSV_A && SSV_A_DIR_INVERT) ||
               (id == COIL_SSV_B && SSV_B_DIR_INVERT);
    return inv ? !DIR_FWD_LEVEL : DIR_FWD_LEVEL;
}

// PRV is a Vickers KFDG4V-3 proportional valve used on/off: its coils (1.87 ohm,
// 2.7 A max) must never see the full supply. Every PRV drive (switch-on, hold,
// fast-off pulse) is clamped to prv_duty, which is itself clamped to PRV_DUTY_LIMIT.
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
        pwm_pct(c->pwm_pin, coil_duty(id, 100));
        c->on = true;
        c->holding = false;
        c->t_on_us = now;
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
        if (is_prv((coil_id_t)i)) continue;   // PRV runs at prv_duty throughout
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

static bool byp_open_now(void) { return coils[COIL_BYP].on == (bool)BYP_ENERGISED_IS_OPEN; }
static const char *byp_state_name(void) {
    return byp_open_now() ? (coils[COIL_BYP].on ? "OPEN (energised)" : "OPEN (de-energised)")
                          : (coils[COIL_BYP].on ? "CLOSED (energised)" : "CLOSED (de-energised)");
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
#define MAX_STEPS (8 * MAX_CYCLE_N + 16)
#define MAX_LOG   MAX_STEPS

typedef struct {
    int64_t t_us;       // offset from sequence start
    int8_t coil;        // coil_id_t, or -1 for "end marker"
    bool on;
    uint8_t tag;        // switch number within a cycle (0 = setup / single)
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
    seq.steps[seq.n++] = (step_t){t_ms * 1000, (int8_t)coil, on, seq_tag};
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
    for (int i = 0; i < seq.n; i++) seq.steps[i].t_us -= tmin;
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
        if (seq.log[i].coil < 0) continue;
        if (seq.log[i].tag)
            printf("  #%-2u ", seq.log[i].tag);
        else
            printf("      ");
        printf("t = %10lld us  %-6s %s\n", (long long)seq.log[i].t_us,
               coils[seq.log[i].coil].name, seq.log[i].on ? "ON" : "off");
    }
    printf("State: PRV %s, SSV %s, bypass %s\n> ", pos_name(prv_pos()), pos_name(ssv_pos()),
           byp_state_name());
}

static void seq_service(uint64_t now) {
    if (!seq.active) return;
    while (seq.idx < seq.n && now >= seq.t0 + (uint64_t)seq.steps[seq.idx].t_us) {
        step_t *s = &seq.steps[seq.idx++];
        uint64_t t = time_us_64();
        if (s->coil >= 0) {
            coil_set((coil_id_t)s->coil, s->on, t);
            event_pulse(t);
        }
        if (seq.nlog < MAX_LOG)
            seq.log[seq.nlog++] = (log_t){(int64_t)(t - seq.t0), s->coil, s->on, s->tag};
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
typedef struct { pos_t prv, ssv; bool byp_open; } plan_t;

static plan_t plan_now(void) { return (plan_t){prv_pos(), ssv_pos(), byp_open_now()}; }

// Queue the bypass to open or close (maps to the coil via BYP_ENERGISED_IS_OPEN).
static void seq_byp(int64_t t, bool open) {
    seq_add(t, COIL_BYP, open == (bool)BYP_ENERGISED_IS_OPEN);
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
    if (!p->byp_open) { seq_byp(t, true); p->byp_open = true; }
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
    if (p->byp_open) { seq_byp(t, false); p->byp_open = false; t += PRM(P_BYP_LEAD); }
    pos_t st = ssv_for_rail(rail);
    queue_two_coil(COIL_SSV_A, COIL_SSV_B, p->ssv, st, t, 0);
    p->ssv = st;
    t += PRM(P_SSV_TO_PRV);
    queue_two_coil(COIL_PRV_A, COIL_PRV_B, p->prv, rail, t, PRM(P_PRV_DEAD));
    if (p->prv != POS_OFF) t += PRM(P_PRV_DEAD);
    p->prv = rail;
    t += PRM(P_MOTOR);
    queue_two_coil(COIL_SSV_A, COIL_SSV_B, st, POS_OFF, t, 0);
    p->ssv = POS_OFF;
    t += PRM(P_BYP_GAP);
    seq_byp(t, true);
    p->byp_open = true;
    return t;
}

static bool coils_planned_byp_on(const plan_t *p) {
    return p->byp_open == (bool)BYP_ENERGISED_IS_OPEN;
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
    if (p.prv != start || p.ssv != POS_OFF || !p.byp_open)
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
    if (coils_planned_byp_on(&p)) seq_add(t, COIL_BYP, false);   // all coils off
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
    if (ca == COIL_SSV_A && target != POS_OFF && byp_open_now()) {
        seq_byp(0, false);                    // interlock: close bypass before SSV shifts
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
    seq_byp(t, open);
    seq_add(t, -1, false);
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
        "  stop          all valves off now (also: STOP button)\n"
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
           gpio_get(PIN_BYP_FLT) ? "ok" : "FAULT");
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
                        if (coils[k].on) pwm_pct(coils[k].pwm_pin, coil_duty((coil_id_t)k, 100));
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
    out_init(PIN_SYNC, 0);
    out_init(PIN_EVENT, 0);
    out_init(PIN_LED, 0);
    gpio_init(PIN_BYP_FLT);     gpio_pull_up(PIN_BYP_FLT);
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
        bool flt = gpio_get(PIN_BYP_FLT);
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
