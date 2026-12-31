# Pico 2 controller and logger for the Maxon EC 90 flat on an ESCON 50/5
# Open this folder with the Raspberry Pi Pico VS Code extension ("Import Project").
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
set(PICO_BOARD pico2 CACHE STRING "Board type")

include(pico_sdk_import.cmake)

project(maxon_control C CXX ASM)

pico_sdk_init()

add_executable(maxon_control
    src/main.c
)

target_include_directories(maxon_control PRIVATE ${CMAKE_CURRENT_LIST_DIR}/src)

target_link_libraries(maxon_control
    pico_stdlib
    hardware_pwm
    hardware_adc
    hardware_gpio
    hardware_watchdog
    hardware_clocks
)

pico_set_program_name(maxon_control "maxon_control")
pico_set_program_version(maxon_control "1.0")

# Commands and log over USB serial; UART left free.
pico_enable_stdio_usb(maxon_control 1)
pico_enable_stdio_uart(maxon_control 0)

pico_add_extra_outputs(maxon_control)
