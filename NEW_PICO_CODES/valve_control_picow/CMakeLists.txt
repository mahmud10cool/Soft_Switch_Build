# Valve controller for the hydraulic soft-switch testbed, Pico W (RP2040) build.
# Made for a VS Code Pico extension project called valve_control_picow (board Pico W,
# console over USB). If the extension wrote its own CMakeLists.txt, keep ITS
# "DO NOT EDIT" block (it has the right SDK and toolchain versions) and copy the rest.
cmake_minimum_required(VERSION 3.13)

set(CMAKE_C_STANDARD 11)
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)

# == DO NOT EDIT THE FOLLOWING LINES for the Raspberry Pi Pico VS Code Extension to work ==
if(WIN32)
    set(USERHOME $ENV{USERPROFILE})
else()
    set(USERHOME $ENV{HOME})
endif()
set(sdkVersion 2.3.1)
set(toolchainVersion 15_2_Rel1)
set(picotoolVersion 2.3.1)
set(picoVscode ${USERHOME}/.pico-sdk/cmake/pico-vscode.cmake)
if (EXISTS ${picoVscode})
    include(${picoVscode})
endif()
# ====================================================================================
set(PICO_BOARD pico_w CACHE STRING "Board type")

include(pico_sdk_import.cmake)

project(valve_control_picow C CXX ASM)

pico_sdk_init()

add_executable(valve_control_picow valve_control_picow.c)

pico_set_program_name(valve_control_picow "valve_control_picow")
pico_set_program_version(valve_control_picow "1.0")

# Commands and log over USB serial; UART off (GP0/GP1 are the ESCON speed and direction).
pico_enable_stdio_uart(valve_control_picow 0)
pico_enable_stdio_usb(valve_control_picow 1)

target_link_libraries(valve_control_picow
    pico_stdlib
    hardware_pwm
    hardware_adc
    hardware_gpio
    hardware_watchdog
    hardware_clocks
)

target_include_directories(valve_control_picow PRIVATE ${CMAKE_CURRENT_LIST_DIR})

pico_add_extra_outputs(valve_control_picow)
