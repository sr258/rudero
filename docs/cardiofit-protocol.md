# Cardiofit rowing machine: Bluetooth LE protocol

This document describes how SportPlus rowing machines with a "Cardiofit" console talk over Bluetooth LE, and how Rudero uses that protocol. It is the reference for the parser and command code in `app/RowerKit/Sources/RowerKit/Protocol/`.

## Sources and how binding they are

The protocol was reconstructed for interoperability from three sources:

- **Captures:** Bluetooth recordings of the console (one made while the third-party app Kinomap was connected) and app logs of real workouts. The ones the tests use are in `app/RowerKit/Tests/RowerKitTests/Fixtures/captures/`.
- **The author's own 2022 proof of concept**, which read values and set the resistance on the same rower.
- **An analysis of the vendor app** ("Cardiofit" 2.2.5 for Android, no longer distributed), limited to packet formats, field meanings and commands. No vendor code is part of this repository.

> **Binding:** packet formats, field meanings and commands (sections 2 to 5).
> **Not binding:** how the vendor app connected, waited and timed its writes. That app had serious connection problems on iOS, so Rudero uses its own connection flow (section 6). Where the vendor app's behaviour is mentioned, it is for context only.

Markers used below: **[open]** means observed, but the meaning is unknown.

## 1. Transport

| | |
|---|---|
| Advertised name | `Cardiofit` (compare case-insensitively) |
| Service | `FFF0` (`0000FFF0-0000-1000-8000-00805F9B34FB`) |
| Notify (console → app) | `FFF1`: enable notifications through the CCC descriptor |
| Write (app → console) | `FFF1`, write with response. The vendor app wrote to `FFF2`; the console accepts both. Rudero uses `FFF1`; `FFF2` is a fallback if commands ever stop arriving. |
| Heart rate strap | Standard Heart Rate service `180D`, characteristic `2A37` (separate device) |

The console may have to be put into Bluetooth mode with its Bluetooth button before it advertises.

## 2. Frame format, checksum and numbers

```
<type> <data …> <checksum>
checksum = (sum of all previous bytes) mod 256
```

- The checksum applies in both directions. Frames with a wrong checksum or an unexpected length are dropped.
- Measured values are **BCD over two bytes**: `01 23` = 123, maximum 9999. Exceptions: heart rate and level are **binary**.
- **Notifications are not frames.** One notification can hold two frames back to back (18 or 20 bytes), and one frame can be split over two notifications (`2030…00` followed by `00000050`). The vendor app treated every notification as one frame and lost such data. Rudero buffers the bytes and cuts out frames by start byte, length and checksum (`FrameBuffer`). For a status frame it additionally requires valid BCD in distance and calories, because two back-to-back 6-byte frames (section 5) can pass the 1-byte checksum by chance.

## 3. Type `0x40`: user data and device info

### 3.1 User data (app → console), 5 bytes

| Byte | Value | Meaning |
|---|---|---|
| 0 | `40` | type |
| 1–2 | `00 9A` | constant 154, hard-coded in the vendor app; meaning unknown **[open]** |
| 3 | weight in kg, binary | user weight |
| 4 | checksum | |

Example with 70 kg: `40 00 9A 46 20`. The console answers with device info (3.2). **Rudero never sends this command**: the console sends device info on its own after connecting, and values arrive without it.

### 3.2 Device info (console → app), 9 bytes

| Byte | Meaning | Rowing machine (captured) |
|---|---|---|
| 0 | `40` | `40` |
| 1 | console units: `04` = metric, otherwise imperial | `04` |
| 2 | device type, see below | `52` |
| 3 | treadmill: maximum speed × 10; other devices: **maximum level** | `18` = 24 |
| 4 | treadmill: minimum speed × 10; other devices: **minimum level** | `01` = 1 |
| 5 | maximum incline | `01` |
| 6 | minimum incline | `01` |
| 7 | unused | `00` |
| 8 | checksum | `B1` |

The console repeats it about once per second while no workout runs. Rudero uses it when it arrives and never waits for it; without it, levels 1–24 are assumed.

Device types:

| Code | Device |
|---|---|
| `52` | **rowing machine with motorised resistance** (level set by the app) |
| `56` | **rowing machine with manual brake** (display only, no level control, no programs) |
| `64` | treadmill |
| `78` | exercise bike |
| `8C` | elliptical trainer |
| `A0` | stepper |
| `96` | manual bike |
| `86` | manual elliptical trainer |

Rudero supports `52` and `56`.

## 4. Type `0x20`: status (console → app), 12 bytes

Sent about once per second. Two consecutive frames alternate between stroke rate and stroke count (byte 1, bit 4).

| Byte | Format | Meaning |
|---|---|---|
| 0 | | `20` |
| 1 | bit field | **flags**, see 4.1 |
| 2–3 | BCD | bit 4 = 1: **strokes per minute**; bit 4 = 0: **total strokes** (rowing machine and stepper; treadmill and bike: speed × 10) |
| 4–5 | BCD | distance in **units of 10 m** (0.01 mi on an imperial console) |
| 6–7 | BCD | energy in **kcal** |
| 8 | binary | heart rate from the console's hand grips (bpm), 0 = none |
| 9–10 | BCD | power in watts, only valid when flag bit 5 = 0 and byte 9 carries no control bits (never on the rowing machine) |
| 9 | bit field | **console control byte**, see 4.2; overlaps the high power byte |
| 10 | binary | treadmill: incline; other devices: **level shown on the console** (taken over when it is inside min…max) |
| 11 | | checksum |

Examples:

- `20 30 00 28 00 04 00 01 00 00 00 7D`: 28 strokes/min, 40 m, 1 kcal
- `20 20 00 08 00 04 00 01 00 00 00 4D`: 8 strokes, 40 m, 1 kcal

### 4.1 Byte 1: flags

| Bit | Mask | Meaning |
|---|---|---|
| 6 | `0x40` | treadmill only: 0 = safety key missing |
| 5 | `0x20` | 1 = hide power (always set on the rowing machine) |
| 4 | `0x10` | 1 = bytes 2–3 are a rate (strokes per minute, bike: RPM); 0 = bytes 2–3 are the stroke counter (treadmill and bike: speed × 10) |

So `20 30 …` and `20 20 …` are not different message types, but the same status with bit 4 set or clear. Bytes 2–3 = `AA AE` mark an invalid speed.

### 4.2 Byte 9: console control byte

| Bit | Meaning |
|---|---|
| 7 | mode: only when set is the run state in bits 1–0 valid |
| 6 | the level (treadmill: speed) is being changed on the console; byte 10 holds the new value |
| 5 | the incline is being changed on the console |
| 1–0 | run state: `01` = running, `10` = paused, `00` = stopped |

With bit 7 set, the console's own buttons can start and pause a workout. Set bits 7, 6 and 5 are echoed in the next command (5.1). In the available captures, bytes 9 and 10 were always `00`.

## 5. Type `0x20`: command (app → console), 5 bytes

```
20 <control> <P1> <P2> <checksum>
```

There is no separate "set level" command: every command carries the **complete desired state** (run state and level).

### 5.1 Control byte

| Device | Bit 7 | Bit 6 | Bit 5 | Bits 4–2 | Bits 1–0 |
|---|---|---|---|---|---|
| treadmill | mode echo | speed echo | incline echo | `000` | run state |
| all others | mode echo | level echo | `0` | `000` | run state |

Run state: `01` = running, `10` = paused, `00` = stopped.

### 5.2 Parameters

| Device | P1 | P2 |
|---|---|---|
| treadmill | target speed × 10, binary | target incline, binary |
| motorised rowing machine, bike, elliptical | **target level, binary** | `00` |
| stepper and manual devices | `00` | `00` |

### 5.3 Commands for the rowing machine

| Purpose | Frame |
|---|---|
| running at level LL | `20 01 LL 00 CS` (checksum = LL + `0x21`), e.g. level 9: `20 01 09 00 2A` |
| paused at level LL | `20 02 LL 00 CS` |
| stopped | `20 00 00 00 20` |

Resistance programs are not sent to the console. They run in the app, which changes the level in the command for each segment.

## 6. How Rudero uses the protocol

The connection flow is Rudero's own (details in [ADR 0005](adr/0005-device-layer.md)):

1. Scan, connect to a rower named `Cardiofit`, discover `FFF0` and `FFF1`, subscribe to `FFF1`.
2. From then on, write the **full desired state** (section 5) to `FFF1` on a fixed 1-second tick and immediately on every change. While no workout runs, the desired state is *paused* at level 9.
3. Parse every notification through the frame buffer (section 2). Device info (3.2) sets the device type and level range when it arrives.
4. Treat 3 s without a valid frame as *reconnecting*, and re-establish the link after 10 s.

What the vendor app did and Rudero deliberately does not do: wait a fixed 3 s after connecting, require the `0x40` handshake, answer each status frame after 1.5 s (ping-pong), and resend the last command from a separate keep-alive loop.

## 7. Not provided by the console

- **Workout time:** there is no time field. The app counts time itself.
- **Power** on the rowing machine: hidden by flag bit 5.
- **Speed and pace** on the rowing machine: not sent. Rudero derives the 500 m pace from distance over time.

## 8. Unknown 6-byte frames [open]

Besides the 12-byte status and the 9-byte device info, the captures contain 6-byte frames whose last byte is not a valid sum checksum:

| Head | Count | Examples |
|---|---|---|
| `20 01` | 43 | `20 01 05 02 24 F9`, `20 01 0C 01 3A FE`, `20 01 18 00 E5 FE` |
| `40 05` | 8 | `40 05 32 04 E8 F2`, `40 05 C2 04 28 FE` |
| `20 02` | 3 | `20 02 05 02 34 F9`, `20 02 61 02 94 FE` |
| `20 05` | 2 | `20 05 0A 04 48 F2`, `20 05 52 04 68 F9` |
| `20 03` | 1 | `20 03 61 02 94 FE` |
| `C0 01` | 1 | `C0 01 D2 96 35 FE` |

The first four bytes often look like commands in the format of section 5 (`20 01 LL 00` with plausible levels), so the console may echo received commands with a 2-byte suffix. Some values (`20 01 61 02`) do not fit that idea. Rudero logs these frames as unknown and ignores them. A capture that records sent and received bytes while the level is changed would settle the question.
