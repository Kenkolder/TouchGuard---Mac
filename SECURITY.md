# Security & Privacy

TouchGuard is designed to stay lightweight, local, and transparent:

- **100% local:** No internet access, no analytics, no telemetry, and no external dependencies.
- **No elevated privileges:** Reads the internal motion sensors through standard user-space IOKit HID APIs (`kIOHIDOptionsTypeNone` — never seizes hardware devices) with no `sudo` or special entitlements.
- **Clean hardware state:** Resets sensor `ReportInterval` to `0` when you quit the app.
- **Respectful audio override:** Overriding Mac mute/volume is **off by default**. If enabled, your previous volume and mute state are saved and restored automatically when the alarm stops.

If you discover a security or stability issue, please open a GitHub issue or contact the repository maintainer privately before public disclosure.
