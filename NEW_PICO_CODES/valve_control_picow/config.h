// config.h - pin map and default timing for the soft-switch valve controller.
// Every timing value here is only the power-up default: change any of them at
// run time over USB serial with "set <name> <value>" (type "help").
#pragma once

// ---------------------------------------------------------------------------
// Pin map (GPIO numbers; physical Pico 2 pin numbers in brackets)
// ---------------------------------------------------------------------------
// Wired in header order so each driver is one straight run of adjacent Pico pins.
// Cytron MDD10A #1 -> PRV (now Vickers KFDG4V-3-2C20N, closed centre, 1.87 ohm coils)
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

// Pololu Dual G2 24v14 shield, M1 + M2 -> bypass (Vickers DG4V-3-6C float centre)
//   header M1FLT M1SLP M1DIR M1PWM  GND
//   Pico   GP10  GP11  GP12  GP13   GND
//          [14]  [15]  [16]  [17]   [18]
#define PIN_BYP_FLT     10   // [14] <- M1FLT  (open drain, low = fault)
#define PIN_BYP_SLP     11   // [15] -> M1SLP  (high = driver awake)
#define PIN_BYP_DIR     12   // [16] -> M1DIR
#define PIN_BYP_PWM     13   // [17] -> M1PWM
//   header M2FLT M2SLP M2DIR M2PWM  GND
//   Pico   GP19  GP20  GP21  GP22   GND
//          [25]  [26]  [27]  [29]   [28]
#define PIN_BYP2_FLT    19   // [25] <- M2FLT
#define PIN_BYP2_SLP    20   // [26] -> M2SLP
#define PIN_BYP2_DIR    21   // [27] -> M2DIR
#define PIN_BYP2_PWM    22   // [29] -> M2PWM  (4.7k to GND)

// Operator inputs (to GND, internal pull-ups)
#define PIN_BTN_TRIGGER 14   // [19] soft switch to the other rail
#define PIN_BTN_STOP    15   // [20] all valves off (NOT a substitute for a hardware E-stop)

// Sync outputs to the DAQ Pico (3.3 V push-pull, 330 ohm series resistor)
#define PIN_SYNC        16   // [21] high for the whole duration of a sequence
#define PIN_EVENT       17   // [22] short pulse at every coil change

#define PIN_LED         -1   // Pico W: LED is on the Wi-Fi chip, not used (Pico 2: 25)

// Maxon EC 90 flat via ESCON 50/5 (ESCON Studio: speed mode, Enable & Direction,
// Analog Set Value). TEMPORARY control + DAQ version: GP26-28 are analog inputs.
#define PIN_ESCON_SPEED  0   // [1]  -> 1 k -> ESCON J6 pin 1 AnIN1+ (10 uF to GND at J6 end)
#define PIN_ESCON_DIR    1   // [2]  -> ESCON J5 pin 2 DigIN2 (direction, high active)
#define PIN_ESCON_EN    18   // [24] -> ESCON J5 pin 1 DigIN1 (enable, high active; 10 k to GND)
//                              GND [3] -> ESCON J5 pin 5 GND and J6 pin 2 AnIN1-

// ---------------------------------------------------------------------------
// Logged inputs (Pico ADC, 0-3.3 V; NEVER above 3.3 V on these pins)
// ---------------------------------------------------------------------------
#define PIN_P_CHAMBER        26   // [31] ADC0 <- Trafag chamber, white wire (direct or via divider)
#define PIN_ESCON_SPEED_IN   27   // [32] ADC1 <- 10 k <- ESCON J6 pin 6 AnOUT2 (10 nF to GND at Pico)
#define PIN_TORQUE_IN        28   // [34] ADC2 <- 10 k <- LT1006 pin 6 (Futek torque circuit)
#define ADC_CH_CHAMBER        0
#define ADC_CH_SPEED          1
#define ADC_CH_TORQUE         2
#define ADC_VREF_V         3.33f   // measure the Pico's 3V3 pin and put the real value here

// Chamber psi = V at pin x P_CHAMBER_SCALE + offset ("zero" sets the offset).
//   Trafag straight to GP26:          2000.0f  (0-5 V = 0-10 000 psi)
//   through the 10 k / 15 k divider:  3333.3f
#define P_CHAMBER_SCALE   2000.0f
#define P_CHAMBER_OFFSET     0.0f

// ESCON Studio analog outputs: 0 V .. 3.3 V = the values below.
#define ESCON_AOUT_V0         0.0f
#define ESCON_AOUT_V1         3.3f
#define ESCON_SPEED_AT_V0  -2500.0f   // AnOUT2 actual speed, rpm
#define ESCON_SPEED_AT_V1   2500.0f
#define ESCON_SPEED_OFFSET_RPM 0.0f   // speed read with the shaft still (subtracted); "zero s" measures it

// Futek TRS600 torque (20 N m = 5 V) through the LT1006 board (futek_lt1006_simple.png):
// V at GP28 = V0 - 2 x Vfutek, so torque (N m) = (V - TORQUE_V0_V) x TORQUE_NM_PER_V.
// Range about +-3.2 N m; beyond that the output stops at 0 V or 3.3 V.
// TORQUE_V0_V: measure LT1006 pin 6 with no torque (or type "zero t" each power-up).
// TORQUE_NM_PER_V: -2.0; make it +2.0f if the torque sign comes out the wrong way.
#define TORQUE_V0_V        1.620f
#define TORQUE_NM_PER_V   -2.000f

#define D_OVERSAMPLE           8    // ADC reads averaged per logged value (max 16)
#define DEF_P_HZ            1000    // logging rate
#define DEF_P_POST_MS        500    // keep logging this long after a sequence ends
#define D_LOG_MAX_SAMPLES  20000    // 10 bytes each = 200 KB (20 s at 1 kHz); RP2040 has 264 KB
#define ESCON_V_AT_FULL     3.300f  // ESCON Studio set value: 3.3 V ...
#define ESCON_RPM_AT_FULL   2000    // ... = 2000 rpm, 0 V = 0 rpm
#define ESCON_PIN_HIGH_V    3.300f  // Pico 3V3 pin, measured (PWM high level)
#define ESCON_FILTER_GAIN   (50.0f / 51.0f)   // 1 k series resistor into the ESCON's 50 k input
#define MAXON_MAX_RPM       2000    // default for 'set maxon_max'
#define MAXON_DIR_INVERT    0       // 0: positive rpm = DIR low = CW; 1: swapped

// ---------------------------------------------------------------------------
// Driver behaviour
// ---------------------------------------------------------------------------
#define PWM_FREQ_HZ     16000u  // MDD10A max is 20 kHz; G2 is fine up to 100 kHz
#define DIR_FWD_LEVEL   0       // DIR level used to energise every coil (swap the
                                // coil wires or change this if polarity matters)
#define DEF_BYP_SWAP     0      // 0: Pololu M1 opens the bypass, 1: M2 opens it (set byp_swap)
#define DEF_BYP_HOLD_CLOSED 1   // 1: energise M2 (the close coil) while the bypass is closed
#define PRV_B_DIR_INVERT 1      // 1 = drive PRV coil b with reversed polarity
#define BYP_DIR_INVERT   0      // 1 = drive bypass coil M1 with reversed polarity
#define BYP2_DIR_INVERT  0      // 1 = drive bypass coil M2 with reversed polarity
#define SSV_A_DIR_INVERT 0      // 1 = drive SSV coil a with reversed polarity
#define SSV_B_DIR_INVERT 0      // 1 = drive SSV coil b with reversed polarity
                                // (copy your own values for these four)

// ---------------------------------------------------------------------------
// PRV coil limit: Vickers KFDG4V-3-2C20N proportional valve used on/off
// (nameplate: 2.7 A max, 1.87 ohm at 20 C). The drive is open loop, so the
// duty cap is only right for the supply voltage below: CHANGE IT if the coil
// supply is not 12 V. Average coil current ~= duty x COIL_SUPPLY_V / R.
// ---------------------------------------------------------------------------
// All coil levels below are VOLTS; the code turns them into PWM duty from
// COIL_SUPPLY_V, so only COIL_SUPPLY_V changes when the supply changes.
// It must equal the Mastech setting: the Pico cannot measure it (allowed 11..28 V).
#define COIL_SUPPLY_V      12.0f   // set 18.0f BEFORE raising the supply to 18 V
#define PRV_COIL_OHM        1.87f
#define PRV_COIL_MAX_A      2.7f
#define PRV_DUTY_LIMIT  ((int)(100.0f * PRV_COIL_MAX_A * PRV_COIL_OHM / COIL_SUPPLY_V))  // 5.05 V: 42 % at 12 V, 28 % at 18 V
#define PRV_HOLD_V          4.8f   // PRV continuous average volts (default prv_duty: 40 % at 12 V, 26 % at 18 V)
#define PRV_BOOST_V        12.0f   // PRV switch-on boost average volts (6.4 A cold): 100 % at 12 V, 66 % at 18 V
#define DEF_PRV_BOOST_MS   100     // PRV boost length (set prv_boost), max PRV_BOOST_MAX_MS
#define PRV_BOOST_MAX_MS   300     // hard cap on the boost length
#define PRV_BOOST_MIN_GAP_MS 1000  // no second boost on the same coil within this time

// SSV + bypass coils (Vickers G7 = 12 V, 30 W, ~4.8 ohm): full supply for 'pullin' ms
// (capped at SOL_BOOST_MAX_MS when the supply is above SOL_COIL_V), then a hold
// that averages at most SOL_COIL_V (100 % at 12 V, 66 % at 18 V).
#define SOL_COIL_V         12.0f
#define SOL_BOOST_MAX_MS    100

// ---------------------------------------------------------------------------
// Default timing (milliseconds unless stated)
// ---------------------------------------------------------------------------
#define DEF_BYP_LEAD_MS    200   // bypass closed -> SSV shift (>= pullin keeps current < 5 A)
#define DEF_SSV_TO_PRV_MS  200   // SSV shift -> PRV switch (negative = PRV first)
#define DEF_PRV_DEAD_MS      0   // old PRV coil off -> new PRV coil on
#define DEF_MOTOR_MS      1000   // SSV+PRV switched -> SSV centre (fixed time)
// ssv_auto 1: centre the SSV as soon as the chamber reaches the new rail's pressure
// (the rails are not measured, so give their pressures); 'motor' is then the longest wait.
#define DEF_RAIL_A_PSI       0   // rail A pressure, psi (set rail_a_psi)
#define DEF_RAIL_B_PSI     500   // rail B pressure, psi (set rail_b_psi)
#define DEF_EQ_BAND_PSI     30   // centre when within this many psi of the rail
#define DEF_EQ_LEAD_MS      50   // centre this much early, from the pressure slope (SSV delay)
#define DEF_EQ_MIN_MS       30   // start watching this long after SSV and PRV switched
#define DEF_BYP_GAP_MS       0   // SSV centre -> bypass open
#define DEF_PULLIN_MS      200   // full supply after switch-on before hold (capped at SOL_BOOST_MAX_MS above 12 V)
#define DEF_HOLD_PCT       100   // hold duty % for SSV + bypass; capped to SOL_COIL_V average (66 % at 18 V)
#define DEF_FAST_OFF_MS      0   // reverse-voltage pulse at switch-off (0 = off)
#define DEF_EVENT_PULSE_US 100   // width of each EVENT pulse
#define DEF_DWELL_MS      2000   // "cycle": bypass open -> start of the next switch
#define DEF_CYCLE_N         10   // "cycle": number of switches if not given
#define DEF_SSV_SWAP         0   // 0: to rail A uses SSV coil a, to rail B uses coil b
                                 // 1: swapped

#define FAST_OFF_MAX_MS     20   // safety cap for the reverse pulse
#define WATCHDOG_MS       2000
