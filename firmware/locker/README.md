# Locker firmware (STM32F103C8)

Build (PowerShell, from firmware/locker):

    $env:PATH = "C:\ST\STM32CubeCLT_1.23.0\GNU-tools-for-STM32\bin;C:\ST\STM32CubeCLT_1.23.0\Make\bin;$env:PATH"
    make

Output: build/locker.elf. In Proteus, double-click the STM32F103C8 and set Program File to the full path of build/locker.elf.

Current state: blinks a single LED. Pin and polarity are in src/gpio_map.h (TBD, confirm against the schematic).
Clock: internal HSI 8 MHz, no PLL (TBD).
