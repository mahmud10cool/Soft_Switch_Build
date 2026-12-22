// // config.h - pin map and default timing for the soft-switch valve controller.
// // Every timing value here is only the power-up default: change any of them at
// // run time over USB serial with "set <name> <value>" (type "help").
// #pragma once

// // ---------------------------------------------------------------------------
// // Pin map (GPIO numbers; physical Pico 2 pin numbers in brackets)
// // ---------------------------------------------------------------------------
// // Wired in header order so each driver is one straight run of adjacent Pico pins.
// // Cytron MDD10A #1 -> PRV (Parker D1FSE01, closed centre, 12 V 1.8 A coils)
// //   header DIR1  PWM1  DIR2  PWM2  GND
// //   Pico   GP2   GP3   GP4   GP5   GND
// //          [4]   [5]   [6]   [7]   [8]
// #define PIN_PRV_A_DIR    2   // [4]  -> MDD10A#1 DIR1
// #define PIN_PRV_A_PWM    3   // [5]  -> MDD10A#1 PWM1  (coil a, rail A)
// #define PIN_PRV_B_DIR    4   // [6]  -> MDD10A#1 DIR2
// #define PIN_PRV_B_PWM    5   // [7]  -> MDD10A#1 PWM2  (coil b, rail B)

// // Cytron MDD10A #2 -> SSV (Vickers DG4V-3-8C, tandem centre, 12 V coils)
// //   header DIR1  PWM1  DIR2  PWM2  GND
// //   Pico   GP6   GP7   GP8   GP9   GND
// //          [9]   [10]  [11]  [12]  [13]
// #define PIN_SSV_A_DIR    6   // [9]  -> MDD10A#2 DIR1
// #define PIN_SSV_A_PWM    7   // [10] -> MDD10A#2 PWM1  (coil a)
// #define PIN_SSV_B_DIR    8   // [11] -> MDD10A#2 DIR2
// #define PIN_SSV_B_PWM    9   // [12] -> MDD10A#2 PWM2  (coil b)

// // Pololu Dual G2 24v14 shield, channel M1 -> bypass (Rexroth 4WE6D, 12 V)
// //   header M1FLT M1SLP M1DIR M1PWM  GND
// //   Pico   GP10  GP11  GP12  GP13   GND
// //          [14]  [15]  [16]  [17]   [18]
// #define PIN_BYP_FLT     10   // [14] <- M1FLT  (open drain, low = fault)
// #define PIN_BYP_SLP     11   // [15] -> M1SLP  (high = driver awake)
// #define PIN_BYP_DIR     12   // [16] -> M1DIR
// #define PIN_BYP_PWM     13   // [17] -> M1PWM

// // Operator inputs (to GND, internal pull-ups)
// #define PIN_BTN_TRIGGER 14   // [19] soft switch to the other rail
// #define PIN_BTN_STOP    15   // [20] all valves off (NOT a substitute for a hardware E-stop)

// // Sync outputs to the DAQ Pico (3.3 V push-pull, 330 ohm series resistor)
// #define PIN_SYNC        16   // [21] high for the whole duration of a sequence
// #define PIN_EVENT       17   // [22] short pulse at every coil change

// #define PIN_LED         25   // on-board LED (Pico 2, non-W)

// // ---------------------------------------------------------------------------
// // Driver behaviour
// // ---------------------------------------------------------------------------
// #define PWM_FREQ_HZ     16000u  // MDD10A max is 20 kHz; G2 is fine up to 100 kHz
// #define DIR_FWD_LEVEL   0       // DIR level used to energise every coil (swap the
//                                 // coil wires or change this if polarity matters)
// #define BYP_ENERGISED_IS_OPEN 0 // 4WE6D: energised = bypass path blocked (confirmed
//                                 // by the person 2026-12-16). 1 would invert that.
// #define PRV_B_DIR_INVERT 0      // 1 = drive PRV coil b with reversed polarity
//                                 // (the temporary M2A-fault workaround; 0 = normal)

// // ---------------------------------------------------------------------------
// // Default timing (milliseconds unless stated)
// // ---------------------------------------------------------------------------
// #define DEF_BYP_LEAD_MS    200   // bypass closed -> SSV shift (>= pullin keeps current < 5 A)
// #define DEF_SSV_TO_PRV_MS  200   // SSV shift -> PRV switch (>= pullin keeps current < 5 A)
// #define DEF_PRV_DEAD_MS      0   // old PRV coil off -> new PRV coil on
// #define DEF_MOTOR_MS       500   // PRV switch -> SSV back to centre (motor phase)
// #define DEF_BYP_GAP_MS       0   // SSV centre -> bypass open
// #define DEF_PULLIN_MS      200   // full duty after switch-on before dropping to hold
// #define DEF_HOLD_PCT        60   // hold duty % (100 = no reduction); 60 keeps 3 coils < 5 A
// #define DEF_FAST_OFF_MS      0   // reverse-voltage pulse at switch-off (0 = off)
// #define DEF_EVENT_PULSE_US 100   // width of each EVENT pulse
// #define DEF_DWELL_MS      2000   // "cycle": bypass open -> start of the next switch
// #define DEF_CYCLE_N         10   // "cycle": number of switches if not given
// #define DEF_SSV_SWAP         0   // 0: to rail A uses SSV coil a, to rail B uses coil b
//                                  // 1: swapped

// #define FAST_OFF_MAX_MS     20   // safety cap for the reverse pulse
// #define WATCHDOG_MS       2000

// config.h - pin map and default timing for the soft-switch valve controller.
// Every timing value here is only the power-up default: change any of them at
// run time over USB serial with "set <name> <value>" (type "help").
#pragma once

// ---------------------------------------------------------------------------
// Pin map (GPIO numbers; physical Pico 2 pin numbers in brackets)
// ---------------------------------------------------------------------------
// Wired in header order so each driver is one straight run of adjacent Pico pins.
// Cytron MDD10A #1 -> PRV (Parker D1FSE01, closed centre, 12 V 1.8 A coils)
//   header DIR1  PWM1  DIR2  PWM2  GND
//   Pico   GP2   GP3   GP4   GP5   GND
//          [4]   [5]   [6]   [7]   [8]
#define PIN_PRV_A_DIR    2   // [4]  -> MDD10A#1 DIR1
#define PIN_PRV_A_PWM    3   // [5]  -> MDD10A#1 PWM1  (coil a, rail A)
#define PIN_PRV_B_DIR    4   // [6]  -> MDD10A#1 DIR2
#define PIN_PRV_B_PWM    5   // [7]  -> MDD10A#1 PWM2  (coil b, rail B)

// Cytron MDD10A #2 -> SSV (Vickers DG4V-3-8C, tandem centre, 12 V coils)
//   header DIR1  PWM1  DIR2  PWM2  GND
//   Pico   GP6   GP7   GP8   GP9   GND
//          [9]   [10]  [11]  [12]  [13]
#define PIN_SSV_A_DIR    6   // [9]  -> MDD10A#2 DIR1
#define PIN_SSV_A_PWM    7   // [10] -> MDD10A#2 PWM1  (coil a)
#define PIN_SSV_B_DIR    8   // [11] -> MDD10A#2 DIR2
#define PIN_SSV_B_PWM    9   // [12] -> MDD10A#2 PWM2  (coil b)

// Pololu Dual G2 24v14 shield, channel M1 -> bypass (Rexroth 4WE6D, 12 V)
//   header M1FLT M1SLP M1DIR M1PWM  GND
//   Pico   GP10  GP11  GP12  GP13   GND
//          [14]  [15]  [16]  [17]   [18]
#define PIN_BYP_FLT     10   // [14] <- M1FLT  (open drain, low = fault)
#define PIN_BYP_SLP     11   // [15] -> M1SLP  (high = driver awake)
#define PIN_BYP_DIR     12   // [16] -> M1DIR
#define PIN_BYP_PWM     13   // [17] -> M1PWM

// Operator inputs (to GND, internal pull-ups)
#define PIN_BTN_TRIGGER 14   // [19] soft switch to the other rail
#define PIN_BTN_STOP    15   // [20] all valves off (NOT a substitute for a hardware E-stop)

// Sync outputs to the DAQ Pico (3.3 V push-pull, 330 ohm series resistor)
#define PIN_SYNC        16   // [21] high for the whole duration of a sequence
#define PIN_EVENT       17   // [22] short pulse at every coil change

#define PIN_LED         25   // on-board LED (Pico 2, non-W)

// Pressure sensors: Trafag 8252, 0-10 000 psi, 0-5 V out, each through a
// 2 k (top) / 3 k (bottom) divider into the Pico ADC (0-5 V -> 0-3.0 V).
#define PIN_P_RAIL      26   // [31] ADC0 <- rail pressure
#define PIN_P_CHAMBER   27   // [32] ADC1 <- chamber pressure
#define ADC_CH_RAIL      0
#define ADC_CH_CHAMBER   1

// ---------------------------------------------------------------------------
// Driver behaviour
// ---------------------------------------------------------------------------
#define PWM_FREQ_HZ     16000u  // MDD10A max is 20 kHz; G2 is fine up to 100 kHz
#define DIR_FWD_LEVEL   0       // DIR level used to energise every coil (swap the
                                // coil wires or change this if polarity matters)
#define BYP_ENERGISED_IS_OPEN 0 // 4WE6D: energised = bypass path blocked (confirmed
                                // by the person 2026-12-16). 1 would invert that.
#define PRV_B_DIR_INVERT 1      // 1 = drive PRV coil b with reversed polarity
                                // (the temporary M2A-fault workaround; 0 = normal)
#define BYP_DIR_INVERT 1        // 1 = drive the bypass coil with reversed polarity

#define SSV_A_DIR_INVERT 1      // 1 = drive SSV coil a with reversed polarity
#define SSV_B_DIR_INVERT 1      // 1 = drive SSV coil b with reversed polarity

// ---------------------------------------------------------------------------
// Default timing (milliseconds unless stated)
// ---------------------------------------------------------------------------
#define DEF_BYP_LEAD_MS    200   // bypass closed -> SSV shift (>= pullin keeps current < 5 A)
#define DEF_SSV_TO_PRV_MS  200   // SSV shift -> PRV switch (>= pullin keeps current < 5 A)
#define DEF_PRV_DEAD_MS      0   // old PRV coil off -> new PRV coil on
#define DEF_MOTOR_MS      1000   // PRV switch -> SSV back to centre (motor phase)
#define DEF_BYP_GAP_MS       0   // SSV centre -> bypass open
#define DEF_PULLIN_MS      200   // full duty after switch-on before dropping to hold
#define DEF_HOLD_PCT       100   // hold duty % (100 = no reduction); 60 keeps 3 coils < 5 A
#define DEF_FAST_OFF_MS      0   // reverse-voltage pulse at switch-off (0 = off)
#define DEF_EVENT_PULSE_US 100   // width of each EVENT pulse
#define DEF_DWELL_MS      2000   // "cycle": bypass open -> start of the next switch
#define DEF_CYCLE_N         10   // "cycle": number of switches if not given
#define DEF_SSV_SWAP         0   // 0: to rail A uses SSV coil a, to rail B uses coil b
                                 // 1: swapped

// ---------------------------------------------------------------------------
// Pressure measurement
// ---------------------------------------------------------------------------
#define ADC_VREF_V          3.30f   // measure the Pico's 3V3 pin and put the real value here
// psi = (V at Pico pin) * SCALE + OFFSET.  Sensor 2000 psi/V x divider 5/3 = 3333.3.
#define P_RAIL_SCALE     2000.0f
#define P_RAIL_OFFSET       0.0f    // psi; "zero" measures this at run time
#define P_CHAMBER_SCALE  2000.0f
#define P_CHAMBER_OFFSET    0.0f
#define P_OVERSAMPLE          8     // ADC reads averaged per logged sample
#define DEF_P_HZ           1000     // logging rate during sequences
#define DEF_P_POST_MS       500     // keep logging this long after a sequence ends
#define P_LOG_MAX_SAMPLES 40000     // 8 bytes each = 320 KB (40 s at 1 kHz)

#define FAST_OFF_MAX_MS     20   // safety cap for the reverse pulse
#define WATCHDOG_MS       2000

// Vickers KFDG4V-3 on the PRV outputs: coil current limit
#define COIL_SUPPLY_V      12.0f   // coil supply volts: CHANGE if not 12 V
#define PRV_COIL_OHM        1.87f
#define PRV_COIL_MAX_A      2.7f
#define PRV_DUTY_LIMIT  ((int)(100.0f * PRV_COIL_MAX_A * PRV_COIL_OHM / COIL_SUPPLY_V))
#define DEF_PRV_DUTY_PCT   ((PRV_DUTY_LIMIT) < 40 ? (PRV_DUTY_LIMIT) : 40)
