
#include <stdio.h>
#include "pico/stdlib.h"
#include "hardware/pwm.h"
#include "hardware/clocks.h"
#include "hardware/adc.h"

// ==========================================
// MDD10A configuration
// ==========================================

#define DIR1  2
#define PWM1  3
#define DIR2  4
#define PWM2  5

#define PWM_WRAP  999
#define PWM_FULL  1000

#define HOLD_MS        2000
#define CHANGEOVER_MS    50

// ==========================================
// Pressure sensor configuration
// ==========================================

#define PRESSURE_PIN   26
#define ADC_CHANNEL     0

#define ADC_VREF       3.3f
#define ADC_MAX     4096.0f

#define R1          3300.0f
#define R2          3300.0f

#define SENSOR_VMAX     5.0f
#define PRESSURE_MAX 10000.0f

#define SAMPLE_MS 100

// ==========================================
// Initialize MDD10A channel
// ==========================================

void init_channel(uint pwm_pin, uint dir_pin)
{
    gpio_init(dir_pin);
    gpio_set_dir(dir_pin, GPIO_OUT);
    gpio_put(dir_pin, 0);

    gpio_set_function(pwm_pin, GPIO_FUNC_PWM);

    uint slice = pwm_gpio_to_slice_num(pwm_pin);

    pwm_set_wrap(slice, PWM_WRAP);

    // 10 kHz PWM frequency
    pwm_set_clkdiv(slice,
        clock_get_hz(clk_sys) / 10000000.0f);

    pwm_set_gpio_level(pwm_pin, 0);
    pwm_set_enabled(slice, true);
}

// ==========================================
// Valve control
// ==========================================

void valve_off(void)
{
    pwm_set_gpio_level(PWM1, 0);
    pwm_set_gpio_level(PWM2, 0);
}

void valve_m1(void)
{
    pwm_set_gpio_level(PWM2, 0);
    pwm_set_gpio_level(PWM1, PWM_FULL);
}

void valve_m2(void)
{
    pwm_set_gpio_level(PWM1, 0);
    pwm_set_gpio_level(PWM2, PWM_FULL);
}

// ==========================================
// Read pressure sensor
// ==========================================

float read_pressure_psi(void)
{
    // Average 16 ADC readings
    uint32_t sum = 0;

    for (int i = 0; i < 16; i++)
    {
        sum += adc_read();
    }

    float raw = sum / 16.0f;

    // ADC voltage
    float v_adc = raw * ADC_VREF / ADC_MAX;

    // Recover original sensor voltage
    float v_sensor = v_adc * (R1 + R2) / R2;

    // Convert voltage to pressure
    float pressure =
        (v_sensor / SENSOR_VMAX) * PRESSURE_MAX;

    return pressure;
}

// ==========================================
// Valve states
// ==========================================

typedef enum
{
    M1_ON,
    M1_TO_M2,
    M2_ON,
    M2_TO_M1
} valve_state_t;

// ==========================================
// Main program
// ==========================================

int main()
{
    stdio_init_all();

    // Initialize motor driver
    init_channel(PWM1, DIR1);
    init_channel(PWM2, DIR2);

    valve_off();

    // Initialize pressure sensor
    adc_init();
    adc_gpio_init(PRESSURE_PIN);
    adc_select_input(ADC_CHANNEL);

    sleep_ms(2000);

    printf("MDD10A + Trafag Pressure Sensor\n");
    printf("Time_ms,Valve,Pressure_PSI,Pressure_MPa\n");

    valve_state_t state = M1_ON;

    uint64_t start_time =
        time_us_64() / 1000;

    uint64_t state_start = start_time;
    uint64_t last_sample = start_time;

    valve_m1();

    while (true)
    {
        uint64_t now = time_us_64() / 1000;
        uint64_t elapsed = now - state_start;

        // ----------------------------------
        // Valve switching state machine
        // ----------------------------------

        switch (state)
        {
            case M1_ON:

                if (elapsed >= HOLD_MS)
                {
                    valve_off();
                    state = M1_TO_M2;
                    state_start = now;
                }
                break;

            case M1_TO_M2:

                if (elapsed >= CHANGEOVER_MS)
                {
                    valve_m2();
                    state = M2_ON;
                    state_start = now;
                }
                break;

            case M2_ON:

                if (elapsed >= HOLD_MS)
                {
                    valve_off();
                    state = M2_TO_M1;
                    state_start = now;
                }
                break;

            case M2_TO_M1:

                if (elapsed >= CHANGEOVER_MS)
                {
                    valve_m1();
                    state = M1_ON;
                    state_start = now;
                }
                break;
        }

        // ----------------------------------
        // Pressure measurement
        // ----------------------------------

        if (now - last_sample >= SAMPLE_MS)
        {
            last_sample = now;

            float pressure_psi =
                read_pressure_psi();

            float pressure_mpa =
                pressure_psi * 0.006894757f;

            const char *valve;

            if (state == M1_ON)
                valve = "M1";
            else if (state == M2_ON)
                valve = "M2";
            else
                valve = "OFF";

            printf("%llu,%s,%.2f,%.4f\n",
                (unsigned long long)(now - start_time),
                valve,
                pressure_psi,
                pressure_mpa);
        }

        sleep_ms(1);
    }
}
