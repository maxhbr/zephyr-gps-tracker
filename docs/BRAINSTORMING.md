# Car tracker brainstorming

## What we have decided

- Start with Zephyr on the FRDM-RW612, which is already ordered.
- Keep GNSS acquisition, the speed threshold, and local storage on the main board.
- Record position and speed every second above the threshold.
- Leave room for a separate Meshtastic coprocessor. Home Wi-Fi may never be available.

The receiver, storage medium, threshold value, and radio protocol between boards are still open. The ideas below are proposals to test.

## First experiment — can we recover a drive?

Start at the bench with a recorded or simulated sequence of GNSS fixes. Then repeat the test on a short drive with all network links disabled.

| Scenario | Expected result |
| --- | --- |
| Park with a valid fix | No track points while speed stays below the threshold. |
| Feed 60 consecutive valid one-second fixes above the threshold | Recover 60 ordered points with distinct timestamps. |
| Lose the fix while moving | Leave a visible gap. Never reuse an old position as a new fix. |
| Stop at a light and move again | Recording resumes without manual intervention. |
| Restart with the radio disconnected | Export the earlier points and append new ones without overwriting the old trip. |

A serial CSV export is enough to check the first drive. Plot the route and inspect timestamp gaps before adding radio support.

## Hardware candidates

| Candidate from the discussions | Role and question to resolve |
| --- | --- |
| GNSS Click board on the FRDM-RW612 | First receiver path to investigate. Confirm the exact model, connector routing, Zephyr support, and availability of speed and time at 1 Hz. |
| XIAO with Wio-SX1262 | Possible Meshtastic coprocessor. Check the host interface and whether a disconnected node can be detected without delaying the logger. |
| XIAO with L76K GNSS and Wio-SX1262 | Compact alternative. Check pin conflicts, physical stacking, and driver support for the exact XIAO variant. |
| LILYGO T-BeamSUPREME or ELECROW ThinkNode M5 | Integrated alternatives. Compare modifying Meshtastic firmware with bringing up Zephyr. Review board revisions, licensing, documentation, and maintenance effort before switching. |
| BeagleConnect | Earlier candidate. Revisit if the FRDM prototype exposes a specific limitation. |

## What should a point contain?

Start with UTC time, latitude, longitude, and ground speed. Document units explicitly. A sequence number helps identify missing records and avoid duplicates during export. Keep fix-loss events separate from valid positions.

For a first storage estimate, a hypothetical 32-byte record at 1 Hz uses 115,200 bytes per driving hour. At two hours per day, 30 days would take about 6.9 MB before filesystem overhead. Decide how long to retain trips before choosing storage. Test a full volume and interrupted writes. Decide whether to stop logging or overwrite the oldest trip when space runs out.

## What should go over the mesh?

The key question is what someone at home needs to know. A recent position, a trip summary, and a complete route have different delivery requirements.

- For a recent position, send the newest valid point with its original timestamp when coverage returns. Skip stale queued updates.
- For a trip summary, try start and end times, last position, and distance.
- If the full route must arrive over Meshtastic, measure how much data the link can deliver during a typical contact. Test interrupted transfers and duplicate handling before committing to that design.

Unplug the coprocessor during a drive and compare the local log with a run using the same input and no radio. Keep precise location sharing disabled until the intended recipients and precision are chosen.

## Later experiments

- **Slow traffic.** Compare parked GNSS speed noise with a slow drive. Pick a threshold that preserves the movement of interest. If the tracker repeatedly switches state, try separate start and stop thresholds.
- **Sleep.** Measure parked current and time to the first valid fix after wake-up. Compare periodic wake-ups with a motion interrupt. Check how much of the start of a trip each approach misses.
- **Acceleration.** Sample faster than the one-second logging interval and store the minimum and maximum on each axis for that second. Define the mounting orientation so braking and acceleration can be distinguished. Decide how to handle gravity before interpreting peaks.
