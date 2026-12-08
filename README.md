# Debug-simulator-arm-cortex-m0_plus-setup

This repository provides a fully isolated environment to simulate and debug ARM Cortex-M0+ code (specifically targeting STM32C071RB) on Linux using QEMU and GDB, without requiring actual hardware.

## Status

Functional.

## Requirements

- Linux (Arch recommended)
- `make`
- `arm-none-eabi-gcc`
- `arm-none-eabi-gdb`
- `qemu-system-arm`

## Build

1. Initialize the project:
   ```sh
   ./setup-sim.sh
   ```

2. Build the project:
   ```sh
   make
   ```

## Debug

To build and launch the simulation environment with GDB:

```sh
make debug
```

## Layout

- build/: build output directory
- debug/: GDB configuration files (GDB dashboard)
- INCLUDE/: project header files
- SOURCE/: source code (`.c`, `.s`)
- sim/: simulator GDB scripts
- Makefile: project build rules
- setup-sim.sh: initialization script
- simulate.sh: simulator/GDB launcher
- startup_stm32c071xx.s: startup assembly
- STM32C071RB.ld: linker script
