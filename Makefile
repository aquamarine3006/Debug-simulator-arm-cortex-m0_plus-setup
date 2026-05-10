TARGET    = main
CC        = arm-none-eabi-gcc
OBJCOPY   = arm-none-eabi-objcopy
SIZE      = arm-none-eabi-size

PROJ_DIR  := $(dir $(abspath $(lastword $(MAKEFILE_LIST))))
BUILD_DIR := $(PROJ_DIR)build

SRCS_C    := $(wildcard $(PROJ_DIR)SOURCE/*.c)
# Exclude the root-level startup from the SOURCE glob to prevent double-compile
# if someone accidentally copies it into SOURCE/.
SRCS_S    := $(filter-out $(PROJ_DIR)startup_stm32c071xx.s, \
               $(wildcard $(PROJ_DIR)SOURCE/*.s))
STARTUP_S := $(PROJ_DIR)startup_stm32c071xx.s

OBJS_C    := $(patsubst $(PROJ_DIR)%.c, $(BUILD_DIR)/%.o, $(SRCS_C))
OBJS_S    := $(patsubst $(PROJ_DIR)%.s, $(BUILD_DIR)/%.o, $(SRCS_S))
OBJS_ST   := $(BUILD_DIR)/startup_stm32c071xx.o
OBJS      := $(OBJS_C) $(OBJS_S) $(OBJS_ST)

LDSCRIPT  := $(PROJ_DIR)STM32C071RB.ld

CFLAGS    := -mcpu=cortex-m0plus -mthumb -Og -g3 -Wall -Wextra \
             -ffunction-sections -fdata-sections \
             -MMD -MP \
             -I$(PROJ_DIR)INCLUDE

ASFLAGS   := -mcpu=cortex-m0plus -mthumb -g3

LDFLAGS   := -T$(LDSCRIPT) -mcpu=cortex-m0plus -mthumb \
             -nostdlib \
             -Wl,--gc-sections,-Map=$(BUILD_DIR)/$(TARGET).map

all: $(BUILD_DIR)/$(TARGET).elf
	@$(SIZE) $<

$(BUILD_DIR)/$(TARGET).elf: $(OBJS)
	$(CC) $(LDFLAGS) -o $@ $^

$(BUILD_DIR)/%.o: $(PROJ_DIR)%.c | $(BUILD_DIR)
	@mkdir -p $(dir $@)
	$(CC) $(CFLAGS) -c -o $@ $<

$(BUILD_DIR)/%.o: $(PROJ_DIR)%.s | $(BUILD_DIR)
	@mkdir -p $(dir $@)
	$(CC) $(ASFLAGS) -c -o $@ $<

$(OBJS_ST): $(STARTUP_S) | $(BUILD_DIR)
	$(CC) $(ASFLAGS) -c -o $@ $<

$(BUILD_DIR):
	mkdir -p $(BUILD_DIR)

-include $(OBJS_C:.o=.d)

debug: $(BUILD_DIR)/$(TARGET).elf
	bash "$(PROJ_DIR)simulate.sh"

size: $(BUILD_DIR)/$(TARGET).elf
	$(SIZE) $<

clean:
	rm -rf $(BUILD_DIR)

.PHONY: all debug size clean
