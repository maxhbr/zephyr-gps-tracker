# zephyr-gps-tracker

## Goal

Build a Zephyr-based car tracker that records position, UTC time, speed, and fix quality once per second while the car is moving above a configurable speed threshold. Store the trip locally so the full track can be recovered even if the car never connects to home Wi-Fi or reaches a Meshtastic node. Optionally record acceleration minima and maxima for each second.

## First prototype

Use the NXP FRDM-MCXN947 (CPU0, running from internal flash) as the main board with a MikroE GNSS 7 Click receiver and a GY-BMI160 accelerometer. It reads the GNSS receiver, decides when to record, and writes timestamped samples to the separate 8 MiB NOR flash journal. The first milestone is to take a drive with the radios off, survive restarts and power loss, and export the trip over USB.

A 7 MiB journal holds about 64 driving hours at 1 Hz, roughly a month of two-hour daily drives. Plan to export well before a month has passed. If months can pass between downloads, use the NXP FRDM-RW612 or STM32U585 instead.

Later, a XIAO nRF52840 with Wio-SX1262 can act as a Meshtastic coprocessor once local recording survives resets and power loss. The local recording rate stays independent of how often the radio can send.

See the [first](docs/BRAINSTORMING.md) and [second](docs/BRAINSTORMING.2.md) brainstorming notes for hardware options, wiring plans, the proposed record format, open questions, and the test drive plan.
