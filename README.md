# TouchGuard

A native macOS motion-alarm app that uses your Apple Silicon MacBook's **internal accelerometer**, **gyroscope**, and **lid-angle sensor** (via IOKit `AppleSPUHIDDevice` / `AppleSPUHIDDriver`) to sound an alarm whenever someone touches, bumps, lifts, or moves your MacBook while it is left open.

- **Zero `sudo`, zero entitlements, zero external dependencies**
- **5 built-in synthesized alarm sounds** (`AVAudioEngine`): Siren, Car Alarm, Piezo Beep, Sonar Alert, Gentle Chime
- **Minimalist black & white icon** with automatic Light/Dark Dock adaptation (plus a ready-to-compile [`TouchGuard.icon`](TouchGuard.icon/icon.json) bundle for native macOS 26/27 Default / Dark / Clear / Tinted themes via Xcode `actool`)
- **Menu bar + full window UI** with a live rolling accelerometer waveform and trigger threshold line
- **Smart calibration & anti-feedback**: locks your resting baseline during the arm countdown, respects lid state, and pauses briefly after a burst so speaker vibration doesn't re-trigger the alarm

---

## Requirements

- **Apple Silicon MacBook** with internal SPU accelerometer (`AppleSPUHIDDevice`)
- **macOS 14.0 (Sonoma)** or later

---

## Download & Install

1. Download **`TouchGuard-1.0-arm64.dmg`** from this repository (or the **Releases** page).
2. Double-click the `.dmg` file and drag **`TouchGuard.app`** into **`Applications`**.
3. Launch **TouchGuard** from Applications or Spotlight (`Cmd + Space`).

> **First-launch note (Gatekeeper):** Because this open-source app is ad-hoc signed rather than notarized with a paid Apple Developer ID, macOS may warn that it cannot verify the developer the first time you open it. Go to **System Settings → Privacy & Security** and click **Open Anyway**, or run:
> ```bash
> xattr -cr /Applications/TouchGuard.app
> ```

---

## How to Use

1. Place your MacBook on a steady surface, pick a sensitivity preset (**Feather**, **Sensitive**, **Balanced**, or **Firm**), and click **Test Sound** at a comfortable volume.
2. Click **Arm** (default 5-second countdown) and take your hands off the laptop while it calibrates its resting orientation and noise floor.
3. Press **Stop Alarm** / **Disarm** (or `Space` when the window is focused) to silence and disarm.
4. Optionally enable **Override Mac mute & boost system volume during alarm** — your previous volume and mute state are automatically restored when it stops.

---

## Build from Source

Requires macOS Command Line Tools (`xcode-select --install`).

```bash
zsh scripts/build.sh
```

To also package a shareable `.dmg` installer:

```bash
zsh scripts/create_dmg.sh
```

> **Optional native macOS 26/27 adaptive themes:** If full Xcode is installed, `scripts/build.sh` automatically detects `actool` and compiles `TouchGuard.icon` into `Assets.car` for full system-wide Default, Dark, Clear, and Tinted icon themes.

### Sensor Self-Check (no audio played)

```bash
/Applications/TouchGuard.app/Contents/MacOS/TouchGuard --check-sensor
```

---

## Project Structure

```text
TouchGuard/
├── Sources/                 # Native Swift / SwiftUI / IOKit / AVFoundation source code
├── scripts/                 # build.sh, create_dmg.sh, generate_icon.swift
├── TouchGuard.icon/         # Icon Composer bundle for adaptive macOS themes
├── TouchGuard-1.0-arm64.dmg # Ready-to-install macOS disk image
├── LICENSE                  # MIT License
├── COPYRIGHT.md             # Copyright & trademark notice
├── CONTRIBUTING.md          # Contribution guide
├── SECURITY.md              # Privacy & security overview
└── README.md                # This file
```

---

## License

Licensed under the [MIT License](LICENSE). See [COPYRIGHT.md](COPYRIGHT.md) for details.
