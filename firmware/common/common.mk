# Shared build rules. A module Makefile sets TARGET and MODULE_SRCS, then includes this file.
PREFIX  ?= arm-none-eabi-
CC      := $(PREFIX)gcc
SIZE    := $(PREFIX)size

COMMON  := ../common

CPU_FLAGS := -mcpu=cortex-m3 -mthumb
CFLAGS    := $(CPU_FLAGS) -Os -g -std=c11 -Wall -Wextra -Werror -fsigned-char \
             -ffunction-sections -fdata-sections -MD -MP \
             -DSTM32F103xB -Isrc -I$(COMMON)/src -I$(COMMON)/cmsis
LDFLAGS   := $(CPU_FLAGS) -nostartfiles -Wl,--gc-sections -T$(COMMON)/startup/STM32F103C8.ld \
             -Wl,-Map=$(TARGET).map

COMMON_SRCS := $(wildcard $(COMMON)/src/*.c) $(COMMON)/startup/vtable.c
OBJS := $(patsubst %.c,build/%.o,$(MODULE_SRCS)) \
        $(patsubst $(COMMON)/%.c,build/common/%.o,$(COMMON_SRCS))

.PHONY: all clean

all: $(TARGET).elf
	$(SIZE) $<

$(TARGET).elf: $(OBJS)
	$(CC) $(LDFLAGS) $^ -o $@

build/%.o: %.c
	@mkdir -p $(dir $@)
	$(CC) $(CFLAGS) -c $< -o $@

build/common/%.o: $(COMMON)/%.c
	@mkdir -p $(dir $@)
	$(CC) $(CFLAGS) -c $< -o $@

clean:
	rm -rf build

-include $(OBJS:.o=.d)
