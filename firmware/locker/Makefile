PREFIX  ?= arm-none-eabi-
CC      := $(PREFIX)gcc
SIZE    := $(PREFIX)size

TARGET  := build/locker

CPU_FLAGS := -mcpu=cortex-m3 -mthumb
CFLAGS    := $(CPU_FLAGS) -Os -g -std=c11 -Wall -Wextra -Werror -fsigned-char \
             -ffunction-sections -fdata-sections -MD -MP \
             -DSTM32F103xB -Isrc -Icmsis
LDFLAGS   := $(CPU_FLAGS) -nostartfiles -Wl,--gc-sections -Tstartup/STM32F103C8.ld \
             -Wl,-Map=$(TARGET).map

SRCS := $(wildcard src/*.c) startup/vtable.c
OBJS := $(patsubst %.c,build/%.o,$(SRCS))

.PHONY: all clean

all: $(TARGET).elf
	$(SIZE) $<

$(TARGET).elf: $(OBJS)
	$(CC) $(LDFLAGS) $^ -o $@

build/%.o: %.c
	@mkdir -p $(dir $@)
	$(CC) $(CFLAGS) -c $< -o $@

clean:
	rm -rf build

-include $(OBJS:.o=.d)
