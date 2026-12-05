cmake_minimum_required(VERSION 3.20)
project(PanteleimonDrive C ASM)
include(FetchContent)

FetchContent_Declare(freertos
  GIT_REPOSITORY https://github.com/FreeRTOS/FreeRTOS-Kernel.git
  GIT_TAG V11.1.0 GIT_SHALLOW TRUE SOURCE_SUBDIR none)
FetchContent_Declare(mavlink
  URL https://github.com/mavlink/c_library_v2/archive/1a82fdbcbb05c6b6004056fec99c99d700e079b6.zip
  SOURCE_SUBDIR none)
FetchContent_MakeAvailable(freertos mavlink)

set(CPU -mcpu=cortex-m7 -mthumb -mfpu=fpv5-d16 -mfloat-abi=hard)
set(PORT ${freertos_SOURCE_DIR}/portable/GCC/ARM_CM7/r0p1)

add_library(platform OBJECT
  ${freertos_SOURCE_DIR}/tasks.c ${freertos_SOURCE_DIR}/queue.c
  ${freertos_SOURCE_DIR}/list.c ${freertos_SOURCE_DIR}/stream_buffer.c
  ${freertos_SOURCE_DIR}/portable/MemMang/heap_4.c ${PORT}/port.c
  firmware/common/startup.c firmware/common/board.c)
target_include_directories(platform PUBLIC
  firmware/common ${freertos_SOURCE_DIR}/include ${PORT})
target_include_directories(platform SYSTEM PUBLIC ${mavlink_SOURCE_DIR})
target_compile_options(platform PUBLIC ${CPU} -O2 -g -std=c11 -Wall -Wextra
  -Wno-address-of-packed-member -ffunction-sections -fdata-sections)

function(add_firmware name)
  add_executable(${name}.elf ${ARGN})
  target_link_libraries(${name}.elf PRIVATE platform)
  target_link_options(${name}.elf PRIVATE ${CPU} -nostartfiles
    --specs=nano.specs --specs=nosys.specs -Wl,--gc-sections
    -T${CMAKE_SOURCE_DIR}/firmware/common/stm32h743.ld)
endfunction()

add_firmware(companion firmware/companion/main.c firmware/companion/drive_policy.c)
add_firmware(autopilot_stub firmware/autopilot_stub/main.c)
