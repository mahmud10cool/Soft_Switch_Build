// config.h - pins and scaling for the Maxon Pico (EC 90 flat on an ESCON 50/5).
#pragma once

// ---------------------------------------------------------------------------
// Pins: GPIO number, physical Pico 2 pin in [ ]. Same positions as in
// pico_valve_control_today, so each ESCON wire moves across one for one.
// ---------------------------------------------------------------------------
#define PIN_ESCON_SPEED       0   // [1]  -> 1 k -> ESCON J6 pin 1 AnIN1+ (10 uF to GND at J6 end)
#define PIN_ESCON_DIR         1   // [2]  -> ESCON J5 pin 2 DigIN2 (direction, high active)
#define PIN_ESCON_EN         18   // [24] -> ESCON J5 pin 1 DigIN1 (enable, high active; 10 k to GND)
#define PIN_ESCON_SPEED_IN   27   // [32] <- 10 k <- ESCON J6 pin 6 AnOUT2 (10 nF to GND at Pico)
#define PIN_ESCON_CURRENT_IN 28   // [34] <- 10 k <- ESCON J6 pin 5 AnOUT1 (10 nF to GND at Pico)
#define ADC_CH_SPEED          1   // GP27
#define ADC_CH_CURRENT        2   // GP28
#define PIN_BTN_STOP         15   // [20] optional push button to GND: motor off
#define PIN_LED              25   // on-board LED

// ---------------------------------------------------------------------------
// MEASURE THESE TWO ON THIS PICO (multimeter, black lead on a GND pin).
// They differ from board to board: the valve Pico has 3.21 and 3.24.
// ---------------------------------------------------------------------------
#define ADC_VREF_V          3.300f   // volts at ADC_VREF, pin 35 (scales speed and current)
#define PIN_HIGH_V          3.300f   // volts at 3V3(OUT), pin 36 (scales the speed command)

// ---------------------------------------------------------------------------
// ESCON Studio settings (must match the ESCON)
// ---------------------------------------------------------------------------
#define ESCON_V_AT_FULL     3.300f   // AnIN1 set value: 3.3 V ...
#define ESCON_RPM_AT_FULL   2000     // ... = 2000 rpm, 0 V = 0 rpm
#define ESCON_AOUT_V1       3.300f   // analog outputs: 0 V .. 3.3 V =
#define ESCON_SPEED_AT_V0  -2500.0f  //   AnOUT2 actual speed, rpm
#define ESCON_SPEED_AT_V1   2500.0f
#define ESCON_CURRENT_AT_V0  -10.0f  //   AnOUT1 actual current, A
#define ESCON_CURRENT_AT_V1   10.0f
#define ESCON_FILTER_GAIN  (50.0f / 51.0f)  // 1 k series resistor into the ESCON's 50 k input
#define MAXON_DIR_INVERT    0        // 0: positive rpm = DIR low (CW); 1: swapped

// ---------------------------------------------------------------------------
// Power-up defaults (change at run time with "set <name> <value>")
// ---------------------------------------------------------------------------
#define DEF_LOG_HZ       1000        // samples per second
#define DEF_RAMP         2000        // rpm per second
#define DEF_MAXON_MAX    2000        // rpm, highest speed the maxon command accepts
#define DEF_USB_STOP     1           // 1: motor off when the serial port closes

#define ADC_OVERSAMPLE   8           // ADC reads averaged per logged value (max 16)
#define LOG_BUF_SAMPLES  16384       // buffer if the PC is slow: 16 s at 1 kHz
#define WATCHDOG_MS      2000
