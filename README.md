# ZED-F9P NTRIP Caster Console (`ntrip_app_ublox`)

Cross-platform Flutter desktop & mobile console (**Android / Linux / Windows**) for monitoring and configuring the `f9p-ntrip-server` (`8002` WGS84 / `8003` CGCS2000 JSON API).

## Features
- **Live F9P & GNSS Telemetry**: Module/firmware info, FixType, satellite count, PDOP, live Lat/Lon/Alt, hAcc/vAcc, Survey-In & RTCM3 frame counters.
- **External NTRIP (CORS) Continuous Correction**: Automatically uses the host device's network (Wi-Fi / 4G / Ethernet) to route CORS corrections to the F9P board with zero manual proxy configuration; persists last-entered credentials; stays connected until manual logout; one-click lock of converged RTK Fixed position as Fixed Base Station.
- **Base Station & RTCM3 Configuration**: Switch between `RTCM33GRCE` / `RTCM33GRC`, `MSM4` / `MSM7`, GNSS constellations, baudrate, Survey-In, Locked Fixed Position, and Manual Custom Fixed Coordinates.
- **Connected NTRIP Clients**: Live table of active rover connections and transfer statistics.

## Local Build (Linux x64)
```bash
flutter pub get
flutter analyze
flutter test
flutter build linux --release
# Run:
./build/linux/x64/release/bundle/f9p_ntrip_console
```

## CI Releases (Android / Linux / Windows)
GitHub Actions workflow `.github/workflows/build_flutter_app.yml` automatically builds:
- `f9p-ntrip-console-android.apk`
- `f9p-ntrip-console-linux-x64.tar.gz`
- `f9p-ntrip-console-windows-x64.zip`
