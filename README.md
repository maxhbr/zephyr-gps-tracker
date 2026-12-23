# zephyr-gps-tracker

## Goal

Build a Zephyr-based car tracker that records position and speed once per second while the car is moving above a configurable speed threshold. Store the trip locally so the full track can be recovered even if the car never connects to home Wi-Fi or reaches a Meshtastic node.

## First prototype

Use the NXP FRDM-RW612 as the main board. It reads a GNSS receiver, decides when to record, and writes timestamped samples to persistent storage. The first milestone is to take a drive with the radios off, restart the tracker, and export the trip over a wired connection.

Later, a separate Meshtastic node could relay selected updates. The local recording rate stays independent of how often the radio can send.

See the [brainstorming notes](docs/BRAINSTORMING.md) for hardware options, open questions, and a proposed test drive.
