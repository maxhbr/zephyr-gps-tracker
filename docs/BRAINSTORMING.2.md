# Car tracker hardware and Zephyr bring-up

23 December 2026 · [zephyr-gps-tracker](https://github.com/maxhbr/zephyr-gps-tracker) · [Hardware census](https://maxhbr.github.io/my-hardware-census/)

**Start with the FRDM-MCXN947, GNSS 7 Click and GY-BMI160.** Run Zephyr on CPU0 from internal flash. Log to the separate 8 MiB NOR device. Add a XIAO nRF52840 with Wio-SX1262 as a Meshtastic coprocessor once recording survives resets and power loss.

The main question is how often someone can retrieve the full history. A 7 MiB journal holds at most 64 driving hours at 32 bytes per second. At two hours per day, plan to export well before a month has passed. If months can pass between downloads, start with the FRDM-RW612 or STM32U585 instead.

These notes consolidate two design discussions. They preserve the alternatives, assumptions and proposed tests. The pin assignments come from documentation. The overlays, runtime behavior and power consumption still need bench verification against the actual boards and project Zephyr revision.

## How the decision changed

> Go in depth and find the best hardware combinations for the car-tracker project. I especially have the "GNSS 7 Click" Board and the xiao GPS Breakout as options available to me.

The initial review of 217 census entries favored the RW612 for its native mikroBUS socket, 64 MiB NOR and optional Wi-Fi. The STM32U585 Discovery stood out for its separate data flash and onboard IMU. The nRF52840 Sense with L76K made the best compact comparison unit.

> can I replace the FRDM-RW612 with my older FRDM-MCXN947 ?

Yes. The MCXN947 was confirmed separately after the census review. It can record independently of the radio, has a native Click socket and keeps application code off the log flash. It trades away onboard Wi-Fi, BLE and most of the RW612's storage. The new choice assumes that periodic USB retrieval or a rolling history is acceptable. Keep the RW612 port available.

## What the tracker must do

- Collect position, UTC, speed and fix quality at 1 Hz. Record while above a configurable speed threshold.
- Keep logging when Wi-Fi, the mesh, the home node or the radio coprocessor is unavailable.
- Recover from power cuts and identify incomplete records. Define what happens when storage fills.
- Optionally sample acceleration faster and save signed minima and maxima on each vehicle axis for each second.
- Reduce consumption while parked. Verify motion wake and time to the first valid fix.
- Send selected updates through Meshtastic. Support USB export of all records. Add BLE or home Wi-Fi where the hardware permits.
- Leave CAN, displays and custom hardware until the logger has completed road tests.

## Primary build

```mermaid
flowchart TD
    G["GNSS 7 Click"] -->|UART| M["FRDM-MCXN947"]
    A["BMI160"] -->|I2C| M
    M --> F["8 MiB NOR journal"]
    M --> U["USB export"]
    M -->|UART| X["XIAO nRF52840 with Wio-SX1262"]
    X -->|LoRa| H["Home Meshtastic node"]
    H -->|USB| S["Home archive"]
```

### Freedom board comparison

| Resource | FRDM-MCXN947 | FRDM-RW612 |
|---|---|---|
| CPU | Two Cortex-M33 cores, up to 150 MHz | Cortex-M33, up to 260 MHz |
| RAM | 512 KiB physical, check CPU0 allocation | 1.2 MB physical, 960 KiB in documented Zephyr target |
| Application | 2 MiB internal flash | External flash, typically XIP |
| Populated external NOR | 64 Mbit = 8 MiB | 64 MiB |
| Serial peripherals | 10 LP Flexcomm instances | 4 Flexcomm instances |
| Expansion and debug | mikroBUS, Arduino, MCU-Link | mikroBUS, Arduino, MCU-Link |
| Wi-Fi and BLE | External hardware needed | Integrated |
| CAN | CAN FD and onboard PHY circuitry | External controller needed |
| Removable storage | J12 microSD footprint normally unpopulated | No dedicated socket assumed |
| Motion | Add BMI160 | Add BMI160 |

Peripheral counts do not guarantee simultaneous header access. Review the pin mux, board revision, fitted components and solder links.

### MCXN947 wiring plan

| Role | Controller and pins | Bring-up check |
|---|---|---|
| GNSS | FC5 / LPUART5, J5 pin 3 P1_16 RX and pin 4 P1_17 TX | MCU RX receives Click TX. Use 3.3 V logic and common ground. Start at 38400 8N1. |
| Click reset | P1_3 | Check touch pad and other shared functions before driving it. |
| BMI160 | FC3 I²C, P1_0 SDA and P1_1 SCL, J5 pins 6 and 5 | Use a breakout or accessible parallel header with the Click installed. Check pull-ups and scan for 0x68 or 0x69. |
| Debug | FC4, P1_8 and P1_9 via MCU-Link | Preserve console and ISP access. |
| Meshtastic candidate | FC2, Arduino D0 P4_3 RX and D1 P4_2 TX | Check alternate MCU-Link connections and combined UART/I²C mode before connecting the radio. |
| Alternative IMU bus | FC2, P4_0 SDA and P4_1 SCL | Default SJ14/SJ15 routing. Validate coexistence with FC2 UART or use FC3. |
| Log | FlexSPI NOR, normally W25Q64JVSSIQ | Read device ID and geometry, then test a dedicated partition. |
| Expansion | SDHC, CAN0 | Inspect J12 and routing first. Defer vehicle integration. |

**GNSS pin conflict.** The onboard P3T1755 temperature sensor shares P1_16 and P1_17 through R55 and R56. Disable conflicting I3C1 use and check the effective pinctrl configuration. Software configuration leaves the physical sensor connected. Inspect the UART signal and error rate before considering resistor changes. Check for camera or alternate Arduino routing on the same pins.

**Radio pin conflict.** FC2 routes D0/D1 through FC2_P3/P2. An [NXP community report](https://community.nxp.com/t5/MCX-Microcontrollers/Using-LPUART2-on-FRDM-947-need-to-do-anything-special/m-p/2358078/highlight/true) describes needing combined LPUART + LPI2C mode for these pins. Verify Zephyr's driver initialization and test loopback. Select another exposed UART if needed.

**Storage caveat.** The optional 512-Mbit Octal part is normally unpopulated. J12 also normally lacks a socket, and SD signals share P2_2 through P2_7 with Arduino PWM routing. Do not count on SD capacity until the board has been inspected.

Start with the ordinary CPU0 target from the application root in a configured Zephyr workspace.

```sh
west build -b frdm_mcxn947/mcxn947/cpu0 .
west flash
```

Keep CPU1 idle. The CPU0 QSPI execution variant changes where firmware boots and may require ROM boot configuration. Logging to external NOR does not require that variant. Inspect `build/zephyr/zephyr.dts` and the generated configuration before writing flash.

### RW612 fallback

| Role | Proposed connection |
|---|---|
| GNSS | FC0, GPIO2 RX and GPIO3 TX, mikroBUS J5 pins 3 and 4. Check SJ6 and SJ8. |
| BMI160 | FC2 I²C, GPIO16 SDA and GPIO17 SCL. Add INT1 on a verified wake-capable input. |
| Debug | FC3 MCU-Link console |
| Radio | FC1, D0 GPIO9 RX and D1 GPIO8 TX. Verify SJ16 and SJ13. |
| Storage | FlexSPI NOR shared with firmware. Test erase latency during GNSS reception. |

The [Zephyr v4.2.1 board definition](https://pigweed.googlesource.com/third_party/github/zephyrproject-rtos/zephyr/%2B/refs/tags/v4.2.1/boards/nxp/frdm_rw612/frdm_rw612_common.dtsi) sets FC0 to disabled USART, FC1 to SPI, FC2 to I²C and FC3 to console. Repurposing FC1 requires changing the peripheral and pinctrl and giving up conflicting SPI uses. Its flash layout reserves 128 KiB for boot and two 3 MiB image slots, leaving 57.875 MiB for storage. Recheck the project's revision and preserve any settings or other existing contents.

Illustrative RW612 overlay from the discussion, for GNSS and motion only. This is specific to the RW612 and has not been compiled.

```dts
/ {
    aliases {
        gnss = &tracker_gnss;
        accel0 = &tracker_accel;
    };
};

&flexcomm0 {
    status = "okay";
    current-speed = <38400>;

    tracker_gnss: gnss {
        compatible = "gnss-nmea-generic";
        status = "okay";
    };
};

&arduino_i2c {
    status = "okay";

    tracker_accel: bmi160@68 {
        compatible = "bosch,bmi160";
        reg = <0x68>;
        status = "okay";
    };
};
```

## Receiver comparison

| Detail | MikroE GNSS 7 Click | Seeed XIAO GNSS breakout |
|---|---|---|
| Module | u-blox NEO-M9N | Quectel L76K |
| Systems | GPS, Galileo, GLONASS, BeiDou, QZSS, up to four concurrent major constellations | Seeed lists GPS, BeiDou, GLONASS and QZSS |
| UART default | 38400 8N1 | 9600 baud |
| Protocol | NMEA and UBX | NMEA and CASIC |
| Interfaces | UART and I²C by default, selectable SPI, separate USB | UART and control pins |
| Size | 57.15 × 25.4 mm | 18 × 21 mm |
| Antenna | Check compatible external active antenna | Active ceramic antenna, short U.FL lead |
| Best role | Reference logger, USB diagnostics and richer receiver metadata | Compact vehicle test unit |

Use Zephyr's generic NMEA driver first. Capture raw output, confirm valid RMC and GGA with matching epochs and check 1 Hz delivery. Reject stale fixes. Compare GNSS ground speed with the stored units. Later evaluate UBX for horizontal, vertical, speed and heading accuracy estimates. The GY-NEO6MV2 with NEO-6M is useful as a legacy NMEA test receiver.

Seeed specifies 1 Hz by default, up to 5 Hz, 41 mA tracking with antenna, 360 µA standby, 30 s unassisted cold start, 5.5 s hot start, 2 m CEP and 0.1 m/s velocity accuracy. These figures are receiver specifications. Measure the complete installation under the windscreen. The rechargeable cell preserves RTC and warm-start state only.

## Compact comparison tracker

Use the single **XIAO nRF52840 Sense** for its LSM6DS3TR-C IMU, 2 MiB external QSPI, BLE, 256 KiB RAM and 1 MiB internal flash. Build for `xiao_ble/nrf52840/sense`. Reserve standard XIAOs for the mesh. Use USB CDC or RTT for debug.

| XIAO pin | nRF52840 | L76K plan | Wio-SX1262 shield |
|---|---|---|---|
| D0 | P0.02 | Control, high in Seeed example | User button to ground |
| D1 | P0.03 | Verify before reuse | DIO1 |
| D2 | P0.28 | Control, high in Seeed example | Radio reset |
| D3 | P0.29 | Candidate expansion | Busy |
| D4 / D5 | P0.04 / P0.05 | Candidate second UART or I²C | NSS / RF switch |
| D6 / D7 | P1.11 / P1.12 | MCU TX / RX | Available at shield level |
| D8 / D9 / D10 | P1.13 / P1.14 / P1.15 | SPI if free | SCK / MISO / MOSI |

Avoid directly stacking the GNSS and radio shields. Driving D0 high conflicts with grounding it through the button, and D2 doubles as radio reset. The separate radio also lets stock Meshtastic firmware handle network changes. Confirm spare GPIOs, pin numbering and second UARTE routing before wiring.

## Other combinations from the census

The original ranking below predates the MCXN947 discussion. Scores were subjective estimates of project fit. They do not measure performance.

| Rank | Combination | Score / 10 | Reason to use it or defer it |
|---|---|---:|---|
| 1 | FRDM-RW612 + GNSS 7 + BMI160 | 9.4 | Native Click, long retention, Wi-Fi. Test XIP write latency. |
| 2 | B-U585I-IOT02A + GNSS 7 | 9.2 | 2 MiB internal flash, 64 MiB OSPI NOR, 8 MiB PSRAM, ISM330DHCX IMU and ST-LINK. Separate wireless module. |
| 3 | XIAO nRF52840 Sense + L76K | 9.0 | Compact, integrated motion and BLE. Limited retention. |
| 4 | Feather STM32F405 Express + GNSS 7 + BMI160 | 8.8 | Two boards available. Use a FeatherWing Proto, 2 MiB NOR journal and microSD archive. Test card removal and failed writes. |
| 5 | XIAO ESP32-S3 Sense + L76K + BMI160 | 8.6 | Wi-Fi and possible microSD. Verify actual Sense daughterboard, physical clearance and SPI card CS GPIO21. |
| 6 | BeagleConnect Freedom + GNSS 7 + BMI160 | 8.3 | Use mikroBUS 2 on DIO21 RX and DIO22 TX. Port 1 shares DIO12/13 with MSP430. Sub-GHz radio alone does not provide Meshtastic. |
| 7 | XIAO nRF54L15 Sense + L76K | 8.2 | Promising for parked current. Confirm Sense variant, external storage, wake and debug workflow. |
| 8 | Wio Terminal + GNSS | 7.9 | Two available. Display, accelerometer and microSD make a useful diagnostic dashboard. |
| 9 | Teensy 4.1 + GNSS 7 + BMI160 | 7.7 | microSD and ample processing power. Check Zephyr integration and sleep current. |
| 10 | XIAO ESP32-C6 + L76K + BMI160 | 7.6 | Three available. Compact Wi-Fi option with shared flash. |

For the STM32U585, connect Click TX to PD9/D0 USART3 RX and Click RX to PD8/D1 USART3 TX with 3.3 V and ground. Keep UART1 for console. Verify the census entry marked MIKROE-3238 before stacking an Arduino Click shield. Its identity, UART routing and voltage selection were unresolved. Direct wiring is the fallback.

For the ESP32-S3 Sense, try `xiao_esp32s3/esp32s3/procpu/sense`. Check the SD device definition separately. The camera expansion does not supply the required IMU.

Further candidates include the MG24 Sense, original Nano 33 BLE Sense with LSM9DS1, nRF7002 DK for wireless development, STM32H747I-DISCO, STM32H7B3I-DK, NUCLEO-H745ZI-Q and NUCLEO-F767ZI. The U585 already combines storage and motion sensing. Keep the MPU-6050 as a spare IMU, the SSD1306 displays for diagnostics and FT232RL or CP2102 adapters for 3.3 V UART capture.

## Recording and storage

### Proposed binary record

```c
struct tracker_record {
    uint32_t timestamp;
    int32_t latitude_e7;
    int32_t longitude_e7;
    uint16_t speed_cms;
    uint16_t heading_cdeg;
    int16_t accel_min_mg[3];
    int16_t accel_max_mg[3];
    uint8_t satellites;
    uint8_t flags;
    uint16_t crc;
};

BUILD_ASSERT(sizeof(struct tracker_record) == 32);
```

Specify UTC epoch seconds, signed degrees scaled by 10⁷, cm/s, hundredths of a degree and milli-g. Define byte order, version, missing-value flags, CRC coverage and invalid heading behavior before freezing the format. Serialize explicitly. Use a journal or segment sequence for export cursors because UTC can repeat or jump. Consider whether an extra CRC is useful if the storage layer already checks each entry.

**Raw capacity** equals usable bytes divided by bytes per record and by 3,600 at 1 Hz. One minute takes 1,920 bytes, one hour 115,200 bytes, eight hours 921,600 bytes and 24 hours 2,764,800 bytes. Only accumulated recording time counts.

| Log allocation | Hours at 32 B | Days at 1 h/day | Days at 2 h/day |
|---|---:|---:|---:|
| 512 KiB | 4.6 | 4.6 | 2.3 |
| 1 MiB | 9.1 | 9.1 | 4.6 |
| 2 MiB | 18.2 | 18.2 | 9.1 |
| 4 MiB | 36.4 | 36.4 | 18.2 |
| 7 MiB | 63.7 | 63.7 | 31.9 |
| 8 MiB | 72.8 | 72.8 | 36.4 |
| 16 MiB | 145.6 | 145.6 | 72.8 |
| 32 MiB | 291.3 | 291.3 | 145.6 |
| 48 MiB | 436.9 | 436.9 | 218.5 |
| 64 MiB | 582.5 | 582.5 | 291.3 |
| 1 GiB | 9,320.7 | 9,320.7 | 4,660.3 |

On the MCXN947, budget 7 MiB for the journal, 512 KiB for settings and synchronization state, and 512 KiB for diagnostics and reserve. On the RW612, try 48 MiB for tracks, 256 KiB each for settings and upload state, 2 MiB for diagnostics and the remainder as reserve. Align partitions to erase boundaries.

At 7 MiB, 24, 20 and 16 bytes per sample would yield about 85, 102 and 127 hours respectively. Measure framing, alignment, spare sectors and wear overhead first. Compact formats may lose motion or quality data.

### Persistence policy

- Evaluate Zephyr FCB for checksummed FIFO entries. Compare with a dedicated append-only journal if overhead is high. Test recovery during writes, erases and rotation.
- Keep configuration in Settings/NVS, checkpoint export progress in batches and use LittleFS for diagnostics if useful. Keep tracking writes independent of optional FATFS archives.
- Use a bounded RAM queue between sampling and flash writes. Measure the longest erase stall and count dropped samples.
- Decide whether to overwrite the oldest unexported trip or stop when full. A rolling buffer should expose lost ranges and a high-water warning. Unlimited offline capture cannot imply unlimited retention.
- Export by sequence with resumable acknowledgements. A mesh position report does not acknowledge the underlying trip archive.

## Motion, states and power

| Setting | Initial experiment |
|---|---|
| GNSS | 1 Hz, valid fixes only for speed decisions |
| Accelerometer | About 100 Hz, ±8 g, gyro off initially |
| Start | Above 5 km/h |
| Stop candidate | Below 2 km/h |
| Stationary timeout | 3 minutes |
| Pre-trigger buffer | 30 seconds in RAM |
| GNSS warm hold | Try 5 minutes, measure energy versus restart time |
| Mesh position | Start at 3 minutes, tune within airtime constraints |

```mermaid
stateDiagram-v2
    [*] --> Acquiring
    Acquiring --> Tracking : Valid fix and movement
    Tracking --> Stationary : Below stop threshold
    Stationary --> Tracking : Movement resumes
    Stationary --> Parked : Inactivity timeout
    Parked --> Acquiring : Motion or ignition
    Acquiring --> Parked : Sustained inactivity
    Tracking --> Acquiring : Fix lost
```

Record fix gaps explicitly. A tunnel should not look like a stop. A pre-trigger buffer only contains data collected while awake. Decide whether to persist pre-trigger points below the threshold or use them only to classify starts.

Mount the IMU rigidly. Calibrate bias, transform axes into vehicle coordinates and compensate for gravity. Keep signed minima and maxima in each GNSS second. With X forward, Y left and Z up, braking should register as negative X. Verify signs with controlled tests. Future uses include cornering, rough-road events and movement while parked. Verify sensor interrupt support and wake-capable pins before relying on motion wake.

Measure active, acquisition, stationary, parked and radio-transmit current. Include debugger, LEDs, PHYs, regulators and antenna. Use the INA219 for initial comparisons and a more sensitive instrument for deep sleep if required. Test the complete assembly at the battery input.

| Average 12 V input current | Charge over 30 days |
|---:|---:|
| 100 mA | 72 Ah |
| 50 mA | 36 Ah |
| 20 mA | 14.4 Ah |
| 10 mA | 7.2 Ah |
| 5 mA | 3.6 Ah |
| 1 mA | 0.72 Ah |
| 0.1 mA | 0.072 Ah |

Below 1 mA parked at the battery is an exploratory target. Start with a vehicle USB adapter. For permanent wiring, address fusing, reverse polarity, jump starts, cranking, overvoltage and load dump. Generic converters and the available Pololu regulators need evaluation against these conditions. Test abrupt power loss on the bench.

## Meshtastic, export and future CAN

The census lists 16 ordinary XIAO nRF52840 boards and three Wio-SX1262 modules. Allocate one pair to the vehicle, one to a USB-connected home receiver and one to development and coverage tests. Connect the correct antenna before transmitting. Use the Seeed XIAO nRF52840 Meshtastic target and check firmware-specific serial pin settings. Start with a serial link test, then evaluate PROTO mode for the protobuf client API.

Send trip starts, stops, parking position, occasional health reports and a position every 2–5 minutes while moving if channel utilization and regional airtime rules permit. Use a private test configuration and review location sharing before road tests.

Two hours of driving produce 230,400 raw bytes. Even at an illustrative 200 useful bytes per packet, that is 1,152 packets before overhead and retries. Prioritize summaries on the mesh. Use USB for bulk history, BLE on suitable boards and optional Wi-Fi at home. If the mesh is the only link, decide which summaries must survive loss of the local archive.

Later, investigate ignition, vehicle speed, RPM, coolant temperature, battery voltage and odometer availability on an authorized vehicle. Check the MCXN947 onboard CAN PHY and termination first. The CAN-SPI Click and two SN65HVD230 modules are alternatives for appropriate interfaces. A transceiver alone does not implement a CAN controller. Keep initial testing independent of the vehicle bus.

## Firmware and validation plan

Keep board overlays and configuration separate from the GNSS, motion, tracker state machine, journal, power and export modules. Resolve board-specific nodes through aliases. Keep transport implementations optional. Use a mock transport and recorded NMEA for repeatable tests. Confirm board overlay names against the project's pinned Zephyr version.

1. Boot MCXN947 CPU0 and capture raw NMEA. Confirm 1 Hz position, speed, fix quality and timestamps with the Zephyr GNSS sample.
2. Verify flash geometry and partition boundaries. Log continuously across a sector rotation. Interrupt power at different points and check sequence continuity on reboot.
3. Add the BMI160, validate orientation and sample counts, then implement motion thresholds, hysteresis and trip boundaries.
4. Implement USB export early enough to inspect test drives. Check interrupted exports, duplicate handling, journal wrap and full storage.
5. Build the nRF52840 Sense + L76K comparison unit. Use identical firmware logic and matched UTC epochs.
6. Test the second UART and a pair of mesh nodes. Disconnect the radio and home receiver during a trip and check that local recording continues.
7. Measure parking current, false wakes and lost time at trip start. Choose the final board, power supply and enclosure from measured results.
8. Revisit RW612 or U585 if retention is insufficient. Add Wi-Fi, removable archives, dashboard or CAN only where needed.

### Paired road tests

| Scenario | Compare |
|---|---|
| Cold morning and warm restart | Time to first valid fix and missing trip start |
| City, motorway and weak reception | Valid-fix fraction, position disagreement and speed agreement |
| Tunnel and underground parking | Fix loss, stale positions and reacquisition time |
| Traffic lights and overnight parking | False trip boundaries, drift, wake count and energy |
| Normal braking, turns and rough road | Peak signs, saturation, axis alignment and time correlation |
| Long journey | Dropped epochs, flash latency, bytes per hour and export completeness |
| Bench power cuts and unavailable radio | Recovery, last complete record, gap count and continued logging |

Use comparable antenna locations and swap positions on repeat runs. Agreement between two receivers cannot establish absolute accuracy without an independent reference.

## References

### Boards and routing

- [NXP FRDM-MCXN947 user manual UM12018, Rev. 2](https://poli.cs.vsb.cz/edu/apps/lab/UM12018-FRDM-MCXN947_Board_User_Manual.pdf) · [Zephyr MCXN947](https://docs.zephyrproject.org/latest/boards/nxp/frdm_mcxn947/doc/index.html)
- [NXP FRDM-RW612 user manual](https://www.mouser.com/pdfDocs/NXP_FRDM-RW612_UM.pdf) · [Zephyr RW612](https://docs.zephyrproject.org/latest/boards/nxp/frdm_rw612/doc/index.html)
- [Zephyr U585 Discovery](https://docs.zephyrproject.org/latest/boards/st/b_u585i_iot02a/doc/index.html) · [ST schematic, page 8](https://www.st.com.cn/resource/en/schematic_pack/mb1551-u585ai1-d01-schematic.pdf#page=8)
- [Feather STM32F405](https://docs.zephyrproject.org/latest/boards/adafruit/feather_stm32f405/doc/index.html) · [BeagleConnect Freedom](https://docs.zephyrproject.org/latest/boards/beagle/beagleconnect_freedom/doc/index.html)
- Zephyr XIAO targets [nRF52840 Sense](https://docs.zephyrproject.org/latest/boards/seeed/xiao_ble/doc/index.html), [nRF54L15](https://docs.zephyrproject.org/latest/boards/seeed/xiao_nrf54l15/doc/index.html), [MG24](https://docs.zephyrproject.org/latest/boards/seeed/xiao_mg24/doc/index.html) and [ESP32-S3](https://docs.zephyrproject.org/latest/boards/seeed/xiao_esp32s3/doc/index.html)

### Receivers, storage and radio

- [GNSS 7 Click schematic](https://download.mikroe.com/documents/add-on-boards/click/gnss_7_click/GNSS_7_Click_Schematic_v102.pdf) · [Click data sheet](https://static6.arrow.com/aropdfconversion/482f9b1f46663b5b1d205353e92f107fbb07022/gnss7click.pdf) · [NEO-M9N integration manual](https://content.u-blox.com/sites/default/files/NEO-M9N_Integrationmanual_UBX-19014286.pdf)
- [Seeed L76K guide](https://wiki.seeedstudio.com/get_start_l76k_gnss/) · [XIAO pin map](https://wiki.seeedstudio.com/XIAO_BLE/) · [Sense microSD selection](https://wiki.seeedstudio.com/two_TF_card/)
- [Zephyr GNSS sample](https://docs.zephyrproject.org/latest/samples/drivers/gnss/README.html) · [Generic NMEA binding](https://docs.zephyrproject.org/latest/build/dts/api/bindings/gnss/gnss-nmea-generic.html) · [BMI160 bindings](https://docs.zephyrproject.org/latest/build/dts/api/compatibles/bosch%2Cbmi160.html)
- [Flash circular buffer](https://docs.zephyrproject.org/latest/services/storage/fcb/fcb.html) · [SDHC](https://docs.zephyrproject.org/latest/hardware/peripherals/sdhc.html)
- [Wio-SX1262 schematic](https://files.seeedstudio.com/products/113010003/Wio-SX1262%20for%20XIAO%20V1.0.pdf) · [Seeed Meshtastic kit](https://wiki.seeedstudio.com/xiao_nrf52840&_wio_SX1262_kit_for_meshtastic/) · [Meshtastic serial configuration](https://meshtastic.org/docs/configuration/module/serial/)
- [TI automotive battery input protection reference design](https://www.ti.com/tool/TIDA-01167)
