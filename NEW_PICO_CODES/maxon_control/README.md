# Maxon Pico

A Pico 2 that only runs and records the Maxon EC 90 flat through the ESCON 50/5. No valves, no pressure.

## Before you connect anything

- Take all the ESCON wires off the valve Pico first. Two Picos must never drive the same ESCON input.
- This Pico can't see the valves. **Centre the SSV before turning the Maxon**, or the pump pushes
  against closed ports.
- `stop` and the STOP button on the valve Pico no longer stop the Maxon. It has its own `stop` here,
  and an optional STOP button on GP15 [20] to GND.

## Wiring

`maxon_wiring.png` has the drawing. The pins are the ones used in `pico_valve_control_today`, so
each wire and its resistor or capacitor moves to the same position on the new Pico.

| Maxon Pico | In between | ESCON 50/5 |
|---|---|---|
| GP18 [24] | 10 k from this wire to GND | J5-1 DigIN1, enable |
| GP1 [2] | | J5-2 DigIN2, direction |
| GND [3] | | J5-5 GND and J6-2 AnIN1- |
| GP0 [1] | 1 k in series, 10 uF to GND at the ESCON end | J6-1 AnIN1+, speed set value |
| GP27 [32] | 10 k in series, 10 nF to GND at the Pico pin | J6-6 AnOUT2, actual speed |
| GP28 [34] | 10 k in series, 10 nF to GND at the Pico pin | J6-5 AnOUT1, actual current |
| AGND [33] | | J6-7 GND |

The ESCON Studio settings stay as they are.

## Set up

1. VS Code, Raspberry Pi Pico extension, **Import Project**, pick this folder (SDK 2.2.0, board Pico 2).
2. Measure two voltages on this Pico: pin 35 (ADC_VREF) and pin 36 (3V3). Put them in `src/config.h`
   as `ADC_VREF_V` and `PIN_HIGH_V`. They are 3.300 now, which is a placeholder. On the valve Pico
   they were 3.21 and 3.24, and a 3 % error there is a 3 % error in the data.
3. Compile and Run. `maxon_control.uf2` is ready-built with the placeholder values.

## First check (serial monitor)

    zero          shaft still; it should remove less than about 50 rpm
    maxon 300     shaft turns
    p             speed should read close to 300
    maxon off

If `zero` is refused with a large rpm, J6 pin 6 or 7 isn't connected properly.

## Commands

| Command | Does |
|---|---|
| `maxon 800`, `maxon -800` | run; changes speed along the ramp, reversals pass through 0 |
| `maxon 0` | hold the shaft still |
| `maxon off`, `stop`, Ctrl+C | disable, shaft coasts |
| `p`, `watch` | speed and current now, or 5 times a second |
| `zero` | take the present reading as 0 rpm and 0 A |
| `log on`, `log off`, `rec 5000` | send data live as CSV |
| `set ramp 2000` | rpm per second (50 to 100000) |
| `set log_hz 1000` | samples per second (10 to 2000) |
| `set maxon_max 2000` | highest speed accepted |
| `set usb_stop 1` | 1: motor off when the serial port closes |
| `status`, `help` | |

The motor is off at power-up and after a reset. With `usb_stop 1` it also turns off when the serial
monitor or MATLAB closes. Settings go back to the `config.h` values at power-up. The highest speed
is 1960 rpm with the placeholder voltages, because of the 1 k filter resistor.

Data columns: `t_us,cmd_rpm,speed_rpm,current_a,enabled`. Data is sent while it is recorded, so there
is no length limit. `CSV_END` reports any lost samples.

## MATLAB

`matlab/maxon_run.m`: set `port` and the `profile` (speed, seconds), close the serial monitor, run.
It saves a CSV and a .mat in `matlab/data/`, prints the steady speed and current of each step, and
plots both signals.

## Tested so far

The firmware compiles without warnings. The firmware and the MATLAB script were run together against
a simulated motor (in Octave). Neither has been run on the real Pico, the ESCON or in MATLAB.
