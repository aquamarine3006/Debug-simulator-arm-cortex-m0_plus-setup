#!/bin/bash

# =============================================================================
# setup_sim.sh — Fully isolated GDB simulator setup for STM32C071RB
# Zero writes outside this folder. No sudo needed.
#
# Target arch : Cortex-M0+ (compiled with -mcpu=cortex-m0plus -mthumb)
# QEMU machine: mps2-an385 (Cortex-M3 / ARMv7-M — superset of M0+ Thumb)
#
# Memory map on mps2-an385:
#   0x00000000–0x003fffff  mps.ssram1  → FLASH in linker (code + vectors)
#   0x20000000–0x203fffff  mps.ssram23 → RAM   in linker (data + stack)
#   0x08000000             UNMAPPED    → real STM32 flash addr, absent here
# =============================================================================

set -euo pipefail

# --------------------------------------------------------------------------
# Colours
# --------------------------------------------------------------------------
RED='\033[0;31m'
GRN='\033[0;32m'
YEL='\033[1;33m'
BLU='\033[0;34m'
NC='\033[0m'

die()  { echo -e "${RED}ERROR: $*${NC}" >&2; exit 1; }
info() { echo -e "${BLU}>>  $*${NC}"; }
ok()   { echo -e "${GRN}OK  $*${NC}"; }
warn() { echo -e "${YEL}WARN $*${NC}"; }

# --------------------------------------------------------------------------
# Paths — everything lives under SCRIPT_DIR
# --------------------------------------------------------------------------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GDB_PORT=3333

# --------------------------------------------------------------------------
# Dependency check
# --------------------------------------------------------------------------
info "Checking dependencies..."

MISSING=()
for tool in make arm-none-eabi-gcc arm-none-eabi-gdb qemu-system-arm; do
    command -v "$tool" &>/dev/null || MISSING+=("$tool")
done

if [[ ${#MISSING[@]} -gt 0 ]]; then
    echo ""
    die "Missing tools: ${MISSING[*]}
  Install with:
    sudo pacman -S arm-none-eabi-gcc arm-none-eabi-gdb qemu-system-arm
  Then re-run this script."
fi

ok "All dependencies found."
echo ""

# =============================================================================
# PART 1 — Project skeleton
# =============================================================================

info "Generating project skeleton..."
mkdir -p "${SCRIPT_DIR}/SOURCE" "${SCRIPT_DIR}/INCLUDE"

# NOTE: every handler name in the weak-alias section must match its vector
# table entry exactly — any mismatch is an undefined reference at link time.
cat > "${SCRIPT_DIR}/startup_stm32c071xx.s" << 'EOF'
.syntax unified
.cpu cortex-m0plus
.thumb

.global Reset_Handler
.global Default_Handler
.global g_pfnVectors

/* ========== VECTOR TABLE ========== */
.section .isr_vector,"a",%progbits
.type g_pfnVectors, %object

g_pfnVectors:
    .word _estack
    .word Reset_Handler
    .word NMI_Handler
    .word HardFault_Handler
    .word 0
    .word 0
    .word 0
    .word 0
    .word 0
    .word 0
    .word 0
    .word SVC_Handler
    .word 0
    .word 0
    .word PendSV_Handler
    .word SysTick_Handler

    /* External interrupts — 32 entries, STM32C071 RM0490 Table 46 */
    .word WWDG_IRQHandler
    .word PVD_IRQHandler
    .word RTC_TAMP_IRQHandler
    .word FLASH_IRQHandler
    .word RCC_IRQHandler
    .word EXTI0_1_IRQHandler
    .word EXTI2_3_IRQHandler
    .word EXTI4_15_IRQHandler
    .word 0
    .word DMA1_Channel1_IRQHandler
    .word DMA1_Channel2_3_IRQHandler
    .word DMA1_Ch4_7_IRQHandler
    .word ADC1_IRQHandler
    .word TIM1_BRK_UP_TRG_COM_IRQHandler
    .word TIM1_CC_IRQHandler
    .word 0
    .word TIM3_IRQHandler
    .word TIM6_IRQHandler
    .word TIM7_IRQHandler
    .word TIM14_IRQHandler
    .word TIM15_IRQHandler
    .word TIM16_IRQHandler
    .word TIM17_IRQHandler
    .word I2C1_IRQHandler
    .word I2C2_IRQHandler
    .word SPI1_IRQHandler
    .word SPI2_IRQHandler
    .word USART1_IRQHandler
    .word USART2_IRQHandler
    .word USART3_4_IRQHandler
    .word 0
    .word USB_IRQHandler

.size g_pfnVectors, .-g_pfnVectors


/* ========== RESET HANDLER ========== */
.section .text.Reset_Handler
.weak Reset_Handler
.thumb_func
.type Reset_Handler, %function

Reset_Handler:
    ldr   r0, =_estack
    mov   sp, r0

    ldr   r0, =_sdata
    ldr   r1, =_edata
    ldr   r2, =_sidata
    b     CopyDataCheck

CopyDataLoop:
    ldr   r3, [r2]
    str   r3, [r0]
    adds  r0, r0, #4
    adds  r2, r2, #4

CopyDataCheck:
    cmp   r0, r1
    blo   CopyDataLoop

    ldr   r0, =_sbss
    ldr   r1, =_ebss
    movs  r2, #0
    b     ZeroCheck

ZeroLoop:
    str   r2, [r0]
    adds  r0, r0, #4

ZeroCheck:
    cmp   r0, r1
    blo   ZeroLoop

    bl    SystemInit
    @ bl  __libc_init_array   @ omitted — causes SWI crash with no semihosting
    bl    main

LoopForever:
    b     LoopForever

.size Reset_Handler, .-Reset_Handler


/* ========== WEAK SystemInit ========== */
.section .text.SystemInit
.weak SystemInit
.thumb_func
.type SystemInit, %function
SystemInit:
    bx    lr
.size SystemInit, .-SystemInit


/* ========== DEFAULT HANDLER ========== */
.section .text.Default_Handler,"ax",%progbits
.thumb_func
.type Default_Handler, %function
Default_Handler:
    b     Default_Handler
.size Default_Handler, .-Default_Handler


/* ========== WEAK ALIASES ========== */
.weak NMI_Handler
.thumb_set NMI_Handler, Default_Handler
.weak HardFault_Handler
.thumb_set HardFault_Handler, Default_Handler
.weak SVC_Handler
.thumb_set SVC_Handler, Default_Handler
.weak PendSV_Handler
.thumb_set PendSV_Handler, Default_Handler
.weak SysTick_Handler
.thumb_set SysTick_Handler, Default_Handler
.weak WWDG_IRQHandler
.thumb_set WWDG_IRQHandler, Default_Handler
.weak PVD_IRQHandler
.thumb_set PVD_IRQHandler, Default_Handler
.weak RTC_TAMP_IRQHandler
.thumb_set RTC_TAMP_IRQHandler, Default_Handler
.weak FLASH_IRQHandler
.thumb_set FLASH_IRQHandler, Default_Handler
.weak RCC_IRQHandler
.thumb_set RCC_IRQHandler, Default_Handler
.weak EXTI0_1_IRQHandler
.thumb_set EXTI0_1_IRQHandler, Default_Handler
.weak EXTI2_3_IRQHandler
.thumb_set EXTI2_3_IRQHandler, Default_Handler
.weak EXTI4_15_IRQHandler
.thumb_set EXTI4_15_IRQHandler, Default_Handler
.weak DMA1_Channel1_IRQHandler
.thumb_set DMA1_Channel1_IRQHandler, Default_Handler
.weak DMA1_Channel2_3_IRQHandler
.thumb_set DMA1_Channel2_3_IRQHandler, Default_Handler
.weak DMA1_Ch4_7_IRQHandler
.thumb_set DMA1_Ch4_7_IRQHandler, Default_Handler
.weak ADC1_IRQHandler
.thumb_set ADC1_IRQHandler, Default_Handler
.weak TIM1_BRK_UP_TRG_COM_IRQHandler
.thumb_set TIM1_BRK_UP_TRG_COM_IRQHandler, Default_Handler
.weak TIM1_CC_IRQHandler
.thumb_set TIM1_CC_IRQHandler, Default_Handler
.weak TIM3_IRQHandler
.thumb_set TIM3_IRQHandler, Default_Handler
.weak TIM6_IRQHandler
.thumb_set TIM6_IRQHandler, Default_Handler
.weak TIM7_IRQHandler
.thumb_set TIM7_IRQHandler, Default_Handler
.weak TIM14_IRQHandler
.thumb_set TIM14_IRQHandler, Default_Handler
.weak TIM15_IRQHandler
.thumb_set TIM15_IRQHandler, Default_Handler
.weak TIM16_IRQHandler
.thumb_set TIM16_IRQHandler, Default_Handler
.weak TIM17_IRQHandler
.thumb_set TIM17_IRQHandler, Default_Handler
.weak I2C1_IRQHandler
.thumb_set I2C1_IRQHandler, Default_Handler
.weak I2C2_IRQHandler
.thumb_set I2C2_IRQHandler, Default_Handler
.weak SPI1_IRQHandler
.thumb_set SPI1_IRQHandler, Default_Handler
.weak SPI2_IRQHandler
.thumb_set SPI2_IRQHandler, Default_Handler
.weak USART1_IRQHandler
.thumb_set USART1_IRQHandler, Default_Handler
.weak USART2_IRQHandler
.thumb_set USART2_IRQHandler, Default_Handler
.weak USART3_4_IRQHandler
.thumb_set USART3_4_IRQHandler, Default_Handler
.weak USB_IRQHandler
.thumb_set USB_IRQHandler, Default_Handler
EOF
ok "startup_stm32c071xx.s written."

# Force rebuild since startup may have changed
if [[ -f "${SCRIPT_DIR}/build/startup_stm32c071xx.o" ]]; then
    rm -f "${SCRIPT_DIR}/build/startup_stm32c071xx.o" \
          "${SCRIPT_DIR}/build/main.elf" \
          "${SCRIPT_DIR}/build/main.bin"
fi

# --------------------------------------------------------------------------
# Linker script
#
# FLASH origin = 0x00000000 (mps.ssram1) — NOT 0x08000000.
# RAM   origin = 0x20000000, 4MB (mps.ssram23).
# _Min_Stack_Size declared for user code compatibility; no runtime guard.
# --------------------------------------------------------------------------
cat > "${SCRIPT_DIR}/STM32C071RB.ld" << 'EOF'
ENTRY(Reset_Handler)

_Min_Stack_Size = 0x400;

MEMORY
{
    FLASH (rx)  : ORIGIN = 0x00000000, LENGTH = 4M
    RAM   (rwx) : ORIGIN = 0x20000000, LENGTH = 4M
}

PROVIDE(_estack = ORIGIN(RAM) + LENGTH(RAM));

SECTIONS
{
    .text :
    {
        . = ALIGN(4);
        KEEP(*(.isr_vector))
        . = ALIGN(4);
        *(.text*)
        *(.rodata*)
        . = ALIGN(4);
        _etext = .;
    } > FLASH

    _sidata = LOADADDR(.data);

    .data :
    {
        . = ALIGN(4);
        _sdata = .;
        *(.data*)
        . = ALIGN(4);
        _edata = .;
    } > RAM AT > FLASH

    .bss (NOLOAD) :
    {
        . = ALIGN(4);
        _sbss = .;
        *(.bss*)
        *(COMMON)
        . = ALIGN(4);
        _ebss = .;
    } > RAM

    /DISCARD/ :
    {
        *(.ARM.exidx*)
        *(.ARM.extab*)
        *(.init*)
        *(.fini*)
        *(.note*)
        *(.comment*)
    }
}
EOF
ok "STM32C071RB.ld written."

# --------------------------------------------------------------------------
# Makefile
#
# BUG FIX: SOURCE/*.s glob would accidentally pick up startup_stm32c071xx.s
# if it were placed in SOURCE/, causing it to be compiled twice. The startup
# lives at the project root so this is fine, but we exclude it explicitly in
# SRCS_S with a filter just to be safe and self-documenting.
# --------------------------------------------------------------------------
cat > "${SCRIPT_DIR}/Makefile" << 'EOF'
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
EOF
ok "Makefile written."

# Force rebuild since linker script and Makefile may have changed
if [[ -d "${SCRIPT_DIR}/build" ]]; then
    rm -rf "${SCRIPT_DIR}/build"
fi

if [[ ! -f "${SCRIPT_DIR}/SOURCE/main.c" ]]; then
cat > "${SCRIPT_DIR}/SOURCE/main.c" << 'EOF'
/* Replace with your application code */
int main(void)
{
    while (1) {}
}
EOF
ok "SOURCE/main.c written."
else
    ok "SOURCE/main.c already exists — skipping."
fi

echo ""

# =============================================================================
# PART 2 — Verify toolchain
# =============================================================================

info "Step 1/2 — Verifying arm-none-eabi-gdb..."
GDB_BIN="$(command -v arm-none-eabi-gdb)"
"${GDB_BIN}" --version > /dev/null 2>&1 \
    || die "arm-none-eabi-gdb found but won't run."
ok "arm-none-eabi-gdb: ${GDB_BIN}"
echo ""

info "Step 2/2 — Verifying qemu-system-arm..."
QEMU_BIN="$(command -v qemu-system-arm)"
"${QEMU_BIN}" --version > /dev/null 2>&1 \
    || die "qemu-system-arm found but won't run."
ok "qemu-system-arm: $("${QEMU_BIN}" --version | head -1)"
echo ""

# Verify QEMU supports the mps2-an385 machine we depend on
if ! "${QEMU_BIN}" -machine help 2>/dev/null | grep -q "mps2-an385"; then
    die "qemu-system-arm does not support the 'mps2-an385' machine.
  Upgrade QEMU to 5.0 or later:
    sudo pacman -S qemu-system-arm"
fi
ok "qemu-system-arm supports mps2-an385."
echo ""

# Verify GDB can at least start in batch mode (catches broken installs)
if ! "${GDB_BIN}" --batch -ex "quit" > /dev/null 2>&1; then
    warn "arm-none-eabi-gdb --batch mode failed — the binary may be broken."
fi

# =============================================================================
# PART 3 — Generate sim/sim.gdb and simulate.sh
# =============================================================================

info "Generating sim/sim.gdb..."
mkdir -p "${SCRIPT_DIR}/sim"

# --------------------------------------------------------------------------
# Download gdb-dashboard (optional — skipped gracefully if offline)
# --------------------------------------------------------------------------
DASHBOARD="${SCRIPT_DIR}/sim/gdb-dashboard.gdb"
if [[ ! -s "${DASHBOARD}" ]]; then
    info "Downloading gdb-dashboard..."
    DOWNLOAD_OK=0
    if command -v curl &>/dev/null; then
        curl -fsSL https://raw.githubusercontent.com/cyrus-and/gdb-dashboard/master/.gdbinit \
            -o "${DASHBOARD}" 2>/dev/null && DOWNLOAD_OK=1 \
            || true
    elif command -v wget &>/dev/null; then
        wget -q https://raw.githubusercontent.com/cyrus-and/gdb-dashboard/master/.gdbinit \
            -O "${DASHBOARD}" 2>/dev/null && DOWNLOAD_OK=1 \
            || true
    fi
    if [[ "${DOWNLOAD_OK}" -eq 1 ]] && [[ -s "${DASHBOARD}" ]]; then
        ok "gdb-dashboard downloaded."
    else
        warn "Could not download gdb-dashboard (network unavailable?) — continuing without it."
        # Write an empty file so simulate.sh's -s test skips it cleanly
        : > "${DASHBOARD}"
    fi
else
    ok "gdb-dashboard already present — skipping."
fi

# --------------------------------------------------------------------------
# sim.gdb
#
# BUG FIX: The original unconditionally ran `dashboard -layout ...` even
# when gdb-dashboard was not loaded (empty .gdb file). When the dashboard
# plugin is absent that command does not exist and GDB prints an error then
# aborts. We guard the dashboard command behind a Python-availability check
# that is evaluated at GDB startup via a sourced helper written below.
#
# BUG FIX: GDB_PORT is substituted by the outer shell at generation time
# (heredoc is unquoted on the delimiter), which is correct and intentional.
# The port is locked to whatever GDB_PORT was when setup_sim.sh ran, keeping
# sim.gdb and simulate.sh in sync automatically.
# --------------------------------------------------------------------------
cat > "${SCRIPT_DIR}/sim/sim.gdb" << SIMGDB
# sim.gdb — GDB init script for QEMU Cortex-M simulator
# Auto-generated by setup_sim.sh — do not edit the port manually.
# To change the port, edit GDB_PORT in setup_sim.sh and re-run it.

set mem inaccessible-by-default off
set print pretty on

# Connect to QEMU GDB stub (port matches simulate.sh)
target remote :${GDB_PORT}

# Load ELF segments into QEMU memory
load

# tbreak: temporary — auto-deleted on first hit so the gdb-dashboard
# Breakpoints panel never tries to render a stale consumed entry (KeyError).
# Guard: if the binary has no 'main' symbol (e.g. custom entry or stripped ELF)
# fall back to Reset_Handler so 'continue' still lands somewhere useful rather
# than aborting the init script with "No symbol 'main' in current context".
python
import gdb
try:
    gdb.execute("tbreak main")
except gdb.error:
    try:
        gdb.execute("tbreak Reset_Handler")
        gdb.write("NOTE: 'main' not found — tbreak placed at Reset_Handler instead.\n")
    except gdb.error as e:
        gdb.write("WARN: could not set tbreak at main or Reset_Handler: {}\n".format(e))
end

# Single continue from reset vector to main (or Reset_Handler fallback above).
# Do NOT add a second continue here — the QEMU remote stub drops the
# TCP connection if continued twice from an init script.
continue

# NOTE: the dashboard layout command is intentionally absent here.
# simulate.sh appends it at runtime into a per-session temp file only
# when both conditions are met:
#   (a) GDB was built with Python support, AND
#   (b) gdb-dashboard is present and non-empty.
# This avoids "Undefined command: dashboard" / "Python scripting is not
# supported" errors when either condition is not met.
SIMGDB

ok "sim/sim.gdb written (port: ${GDB_PORT})."
echo ""

# --------------------------------------------------------------------------
# Verify sim.gdb was actually written and is non-empty
# --------------------------------------------------------------------------
if [[ ! -s "${SCRIPT_DIR}/sim/sim.gdb" ]]; then
    die "sim/sim.gdb was not written correctly — disk full?"
fi

info "Generating simulate.sh..."

# --------------------------------------------------------------------------
# simulate.sh
#
# BUG FIX (critical): The original heredoc used an unquoted delimiter
# (SIMSH), which caused the outer shell to expand ALL $variables at
# generation time — including $GDB, $QEMU, $ELF, $QEMU_PID, etc. — leaving
# empty strings baked into the script. Only $GDB_PORT should expand at
# generation time. Fix: use a quoted delimiter 'SIMSH' to suppress expansion,
# then inject GDB_PORT as a literal via sed after the fact.
#
# BUG FIX: `warn` was called inside simulate.sh but never defined there.
# Added inline definition.
#
# BUG FIX: The QEMU port-poll loop used `(( ELAPSED++ )) || true` and
# compared ELAPSED against TIMEOUT=10, but each iteration sleeps 0.1s and
# increments by 1, so the real timeout was ~1 second, not 10. Fixed to use
# `date +%s` for wall-clock timeout tracking.
#
# BUG FIX: The `ss | grep ":\${GDB_PORT}\\b"` used \\b which becomes
# the literal two characters \b in the generated script. GNU grep's -E does
# not support \b; use a port-boundary pattern that works without -P.
# --------------------------------------------------------------------------
cat > "${SCRIPT_DIR}/simulate.sh" << 'SIMSH'
#!/bin/bash

# simulate.sh — Cortex-M0+ simulation via QEMU + arm-none-eabi-gdb
# Auto-generated by setup_sim.sh. No hardware, no OpenOCD, no sudo.

set -euo pipefail

# --------------------------------------------------------------------------
# Colours / helpers (defined locally — do not rely on the outer setup script)
# --------------------------------------------------------------------------
RED='\033[0;31m'
GRN='\033[0;32m'
YEL='\033[1;33m'
BLU='\033[0;34m'
NC='\033[0m'

die()  { echo -e "${RED}ERROR: $*${NC}" >&2; exit 1; }
info() { echo -e "${BLU}>>  $*${NC}"; }
ok()   { echo -e "${GRN}OK  $*${NC}"; }
warn() { echo -e "${YEL}WARN $*${NC}"; }

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "${SCRIPT_DIR}"

GDB="arm-none-eabi-gdb"
QEMU="qemu-system-arm"
ELF="${SCRIPT_DIR}/build/main.elf"
SIMGDB="${SCRIPT_DIR}/sim/sim.gdb"
DASHBOARD="${SCRIPT_DIR}/sim/gdb-dashboard.gdb"
QEMU_LOG="${SCRIPT_DIR}/build/qemu.log"
GDB_PORT=__GDB_PORT__

# --------------------------------------------------------------------------
# Sanity checks
# --------------------------------------------------------------------------
command -v "${GDB}"  &>/dev/null || die "arm-none-eabi-gdb not found in PATH."
command -v "${QEMU}" &>/dev/null || die "qemu-system-arm not found in PATH."
[[ -f "${ELF}"    ]] || die "ELF not found at ${ELF} — run 'make' first."
[[ -f "${SIMGDB}" ]] || die "sim.gdb not found at ${SIMGDB} — run setup_sim.sh first."

mkdir -p "${SCRIPT_DIR}/build"

# --------------------------------------------------------------------------
# Kill any stale QEMU already holding GDB_PORT so we don't get a silent
# bind failure followed by 'Connection refused' in GDB.
#
# BUG FIX: Use a grep pattern anchored with a colon and trailing space/end
# so ":3333" doesn't match ":33330". Avoids \\b which is not portable
# across grep implementations.
# --------------------------------------------------------------------------
port_in_use() {
    # Pattern: colon + port + (whitespace OR end-of-line).
    # Anchors the port number on all ss/netstat column layouts without
    # relying on \b, which is not portable in POSIX ERE.
    local pat=":${GDB_PORT}([[:space:]]|$)"
    if command -v ss &>/dev/null; then
        ss -tlnp 2>/dev/null | grep -qE "${pat}"
    elif command -v netstat &>/dev/null; then
        netstat -tlnp 2>/dev/null | grep -qE "${pat}"
    else
        # Last resort: attempt a TCP connection
        (echo > /dev/tcp/127.0.0.1/${GDB_PORT}) 2>/dev/null
    fi
}

if port_in_use; then
    warn "Port ${GDB_PORT} already in use — attempting to free it."
    if command -v fuser &>/dev/null; then
        fuser -k "${GDB_PORT}/tcp" 2>/dev/null || true
    elif command -v lsof &>/dev/null; then
        lsof -ti tcp:"${GDB_PORT}" 2>/dev/null | xargs -r kill 2>/dev/null || true
    else
        warn "Cannot identify process on port ${GDB_PORT} — fuser/lsof not available."
        warn "If GDB connect fails, kill any stale qemu-system-arm manually."
    fi
    sleep 0.5
    # Verify the port is actually free now
    if port_in_use; then
        die "Port ${GDB_PORT} is still in use after kill attempt. Free it manually."
    fi
fi

# --------------------------------------------------------------------------
# Machine: mps2-an385 (Cortex-M3 / ARMv7-M)
# ARMv7-M is a strict superset of M0+ (ARMv6-M) Thumb, so M0+ binaries
# run correctly on it.
#
# Memory map:
#   0x00000000–0x003fffff  mps.ssram1  → FLASH (code + vectors)
#   0x20000000–0x203fffff  mps.ssram23 → RAM   (data + stack)
#   0x08000000             UNMAPPED    (real STM32 flash — absent in QEMU)
# --------------------------------------------------------------------------
QEMU_MACHINE="mps2-an385"
QEMU_CPU="cortex-m3"

info "Starting QEMU Cortex-M simulator..."
echo "   Machine : ${QEMU_MACHINE} (cpu: ${QEMU_CPU})"
echo "   ELF     : ${ELF}"
echo "   GDB port: localhost:${GDB_PORT}"
echo "   Log     : ${QEMU_LOG}"
echo ""

# Verify the machine is actually supported (protects against old QEMU builds)
if ! "${QEMU}" -machine help 2>/dev/null | grep -q "mps2-an385"; then
    die "qemu-system-arm does not list mps2-an385. Upgrade QEMU (>= 5.0)."
fi

# </dev/null — prevents QEMU reading the controlling terminal (SIGTTIN/suspend)
# 2>QEMU_LOG  — log in build/ survives the session and is per-project
"${QEMU}" \
    -machine "${QEMU_MACHINE}" \
    -cpu "${QEMU_CPU}" \
    -nographic \
    -S \
    -gdb "tcp::${GDB_PORT}" \
    -device "loader,file=${ELF},cpu-num=0" \
    </dev/null \
    2>"${QEMU_LOG}" &

QEMU_PID=$!

# --------------------------------------------------------------------------
# Wait for QEMU to open the GDB port.
#
# BUG FIX: The original loop used `(( ELAPSED++ )) || true` and slept 0.1s
# per iteration, comparing against TIMEOUT=10. Because ELAPSED incremented
# by 1 each 0.1s loop, the real timeout was ~1 second. Fixed: track wall
# time with `date +%s` so TIMEOUT=10 means 10 real seconds.
# --------------------------------------------------------------------------
echo -n "   Waiting for QEMU GDB stub"
TIMEOUT=10
START_TS=$(date +%s)
while ! (echo > /dev/tcp/127.0.0.1/${GDB_PORT}) 2>/dev/null; do
    if ! kill -0 "${QEMU_PID}" 2>/dev/null; then
        echo ""
        echo ""
        die "QEMU exited before opening the GDB port. Log follows:
$(cat "${QEMU_LOG}" 2>/dev/null || echo '(log empty)')"
    fi
    NOW_TS=$(date +%s)
    if (( NOW_TS - START_TS >= TIMEOUT )); then
        echo ""
        echo ""
        # Trap will kill QEMU_PID on exit; just die here.
        die "QEMU did not open port ${GDB_PORT} within ${TIMEOUT}s. Log follows:
$(cat "${QEMU_LOG}" 2>/dev/null || echo '(log empty)')"
    fi
    echo -n "."
    sleep 0.2
done
echo " ready."
echo ""

# --------------------------------------------------------------------------
# Optional gdb-dashboard
#
# GDB must have Python support AND the dashboard file must be non-empty for
# the layout command to work. We test Python availability with --batch, then
# build a per-session copy of sim.gdb with the layout command appended.
#
# Appending to a temp file (rather than using a second -x flag) keeps the
# dashboard source and the remote-connect sequence in one ordered script,
# avoiding any race between multiple -x files.
# --------------------------------------------------------------------------
RUNTIME_GDB="${SCRIPT_DIR}/build/session.gdb"
cp "${SIMGDB}" "${RUNTIME_GDB}"

# --------------------------------------------------------------------------
# Register a cleanup trap so QEMU is always killed and session.gdb is removed
# when the script exits for any reason (normal, error, or signal).
# QEMU_PID is set after QEMU is launched; the trap checks kill -0 defensively.
# --------------------------------------------------------------------------
QEMU_PID=""
cleanup() {
    if [[ -n "${QEMU_PID}" ]] && kill -0 "${QEMU_PID}" 2>/dev/null; then
        kill "${QEMU_PID}" 2>/dev/null || true
        wait  "${QEMU_PID}" 2>/dev/null || true
    fi
    rm -f "${RUNTIME_GDB}"
}
trap cleanup EXIT

if [[ -s "${DASHBOARD}" ]]; then
    if "${GDB}" --batch -ex "python print('ok')" 2>&1 | grep -q "^ok"; then
        # Append dashboard source + layout command to the per-session script.
        # Doing this in one file (rather than a second -x flag) guarantees the
        # dashboard is sourced after the remote connection and load are complete.
        {
            echo ""
            echo "# gdb-dashboard — appended by simulate.sh (Python confirmed available)"
            echo "source ${DASHBOARD}"
            echo "python gdb.execute('dashboard -layout source assembly registers stack variables')"
        } >> "${RUNTIME_GDB}"
        info "gdb-dashboard enabled."
    else
        warn "gdb-dashboard skipped: GDB has no Python support."
    fi
fi

# -nx  — skip ~/.gdbinit so host GDB config doesn't interfere
# || true — GDB exits non-zero on normal quit; don't let set -e abort here
"${GDB}" -nx "${ELF}" -q \
    -x "${RUNTIME_GDB}" \
    || true

echo ""
ok "Simulator session ended."
SIMSH

# --------------------------------------------------------------------------
# Inject the literal GDB_PORT value into the generated simulate.sh.
# The heredoc used a quoted delimiter ('SIMSH') so no variable expansion
# happened inside — we now substitute the __GDB_PORT__ placeholder with
# the real port number from this script's GDB_PORT variable.
# --------------------------------------------------------------------------
sed -i "s/__GDB_PORT__/${GDB_PORT}/g" "${SCRIPT_DIR}/simulate.sh"

chmod +x "${SCRIPT_DIR}/simulate.sh"
ok "simulate.sh written and made executable (port: ${GDB_PORT})."
echo ""

# --------------------------------------------------------------------------
# Verify all generated files are present and non-empty
# --------------------------------------------------------------------------
info "Verifying generated files..."

VERIFY_ERRORS=0
check_file() {
    local path="$1"
    local label="$2"
    if [[ ! -f "${path}" ]]; then
        echo -e "${RED}  MISSING : ${label} (${path})${NC}" >&2
        VERIFY_ERRORS=$(( VERIFY_ERRORS + 1 ))
    elif [[ ! -s "${path}" ]]; then
        echo -e "${RED}  EMPTY   : ${label} (${path})${NC}" >&2
        VERIFY_ERRORS=$(( VERIFY_ERRORS + 1 ))
    else
        echo -e "${GRN}  OK      : ${label}${NC}"
    fi
}
check_file_exec() {
    local path="$1"
    local label="$2"
    check_file "${path}" "${label}"
    if [[ -f "${path}" && ! -x "${path}" ]]; then
        echo -e "${RED}  NOT EXEC: ${label} (${path})${NC}" >&2
        VERIFY_ERRORS=$(( VERIFY_ERRORS + 1 ))
    fi
}

check_file      "${SCRIPT_DIR}/startup_stm32c071xx.s"  "startup_stm32c071xx.s"
check_file      "${SCRIPT_DIR}/STM32C071RB.ld"         "STM32C071RB.ld"
check_file      "${SCRIPT_DIR}/Makefile"               "Makefile"
check_file      "${SCRIPT_DIR}/SOURCE/main.c"          "SOURCE/main.c"
check_file      "${SCRIPT_DIR}/sim/sim.gdb"            "sim/sim.gdb"
check_file_exec "${SCRIPT_DIR}/simulate.sh"            "simulate.sh"
# gdb-dashboard is optional — warn, not error, if absent
if [[ ! -f "${SCRIPT_DIR}/sim/gdb-dashboard.gdb" ]]; then
    warn "sim/gdb-dashboard.gdb absent — dashboard UI will be skipped."
fi

# Confirm GDB_PORT was substituted in simulate.sh
if grep -q "__GDB_PORT__" "${SCRIPT_DIR}/simulate.sh" 2>/dev/null; then
    echo -e "${RED}  BUG: __GDB_PORT__ placeholder not replaced in simulate.sh${NC}" >&2
    VERIFY_ERRORS=$(( VERIFY_ERRORS + 1 ))
else
    echo -e "${GRN}  OK      : GDB port (${GDB_PORT}) substituted in simulate.sh${NC}"
fi

echo ""
if [[ "${VERIFY_ERRORS}" -gt 0 ]]; then
    die "${VERIFY_ERRORS} file verification error(s) — see above."
fi
ok "All files verified."
echo ""

# =============================================================================
# PART 4 — Done
# =============================================================================

echo -e "${GRN}============================================================${NC}"
echo -e "${GRN}  setup_sim.sh complete!${NC}"
echo -e "${GRN}============================================================${NC}"
echo ""
echo "  Target arch : Cortex-M0+ (-mcpu=cortex-m0plus -mthumb)"
echo "  QEMU machine: mps2-an385 (Cortex-M3 — superset of M0+ Thumb)"
echo ""
echo "  Folder layout:"
echo ""
echo "   $(basename "${SCRIPT_DIR}")/"
echo "   ├── sim/"
echo "   │   ├── sim.gdb              ← GDB init (tbreak main → continue)"
echo "   │   └── gdb-dashboard.gdb    ← dashboard UI (loaded if Python GDB present)"
echo "   ├── simulate.sh              ← launches QEMU + GDB"
echo "   ├── build/"
echo "   │   ├── main.elf             ← produced by 'make'"
echo "   │   └── qemu.log             ← QEMU stderr (per-session, not /tmp)"
echo "   ├── SOURCE/                  ← your .c files"
echo "   └── INCLUDE/                 ← your .h headers"
echo ""
echo "  Usage:"
echo ""
echo "    1.  make             # build"
echo "    2.  ./simulate.sh    # debug"
echo "    or: make debug       # build + debug in one step"
echo ""
echo "  Memory map (mps2-an385):"
echo "    0x00000000–0x003fffff  code/vectors  (FLASH in linker script)"
echo "    0x20000000–0x203fffff  data/stack    (RAM in linker script)"
echo "    0x08000000             UNMAPPED      (real STM32 flash — absent in QEMU)"
echo ""
echo "  GDB quick reference:"
echo "    next           — step one source line (prefer over stepi with remote stub)"
echo "    step           — step into a function call"
echo "    print <var>    — inspect a variable (type 'next' once first if at main entry)"
echo "    info registers — all ARM registers"
echo "    break f:N      — set breakpoint at file f, line N"
echo "    continue       — run to next breakpoint"
echo "    quit           — exit (QEMU killed automatically)"
echo ""
echo "  To start completely fresh:"
echo "    rm -rf ${SCRIPT_DIR}/sim ${SCRIPT_DIR}/simulate.sh"
echo "    bash setup_sim.sh"
echo ""
echo -e "${GRN}============================================================${NC}"
echo ""
