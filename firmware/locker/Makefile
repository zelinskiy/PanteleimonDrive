PREFIX ?= arm-none-eabi-
CC      = $(PREFIX)gcc
OBJCOPY = $(PREFIX)objcopy
SIZE    = $(PREFIX)size

TARGET   = build/locker
CPUFLAGS = -mcpu=cortex-m3 -mthumb
CFLAGS   = $(CPUFLAGS) -O0 -g -Wall -Wextra -fsigned-char -MD -MP -Isrc
LDFLAGS  = $(CPUFLAGS) -nostartfiles -Tstartup/STM32F103C8.ld -Wl,-Map=$(TARGET).map -Wl,--gc-sections

SRCS = $(wildcard src/*.c) startup/vtable.c
OBJS = $(patsubst %.c,build/%.o,$(SRCS))

all: $(TARGET).elf $(TARGET).hex
	$(SIZE) $(TARGET).elf

$(TARGET).elf: $(OBJS)
	$(CC) $(LDFLAGS) $^ -o $@

$(TARGET).hex: $(TARGET).elf
	$(OBJCOPY) -O ihex $< $@

build/%.o: %.c
	@mkdir -p $(dir $@)
	$(CC) $(CFLAGS) -c $< -o $@

clean:
	rm -rf build

-include $(OBJS:.o=.d)
.PHONY: all clean
