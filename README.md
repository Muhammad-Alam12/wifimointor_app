# WiFi Monitor (Flutter · Android)

An honest Wi-Fi and network utility: live connection dashboard, real speed test, local device discovery, router-based per-device usage, data-usage history, live signal monitor and network/security information — with dark & light themes.

> **Principle:** every number shown comes from a real measurement or a real data source. When Android or the router cannot provide something, the app says so instead of estimating it.

---

## Features and where the data comes from

| Feature | Data source | Works on |
|---|---|---|
| Dashboard: status, connection type, SSID, signal, band/frequency, local IP, gateway, internet check | `ConnectivityManager`, `LinkProperties`, `WifiManager.getConnectionInfo()` | All phones (SSID needs location permission + location on) |
| Live upload/download of **this phone** | `TrafficStats` deltas every 2 s (only while the dashboard is visible) | All phones |
| Speed test: download, upload, ping, jitter, duration, server location, history | Real HTTPS transfers to `speed.cloudflare.com` (4 down / 3 up parallel streams, ~10 s each, warm-up excluded); ping/jitter = TCP handshake round-trip time (16 samples, median / mean deviation) | All phones |
| Device scanner: name, IP, MAC*, manufacturer*, status, first/last seen, history, "new device" flag | TCP connect probes (a refused connection proves a host exists), ARP cache when readable, UPnP/SSDP, reverse DNS, IEEE OUI table | All phones, **incomplete by nature** (shown in-app) |
| Router monitoring: model, connected devices, connect/disconnect history, per-device ↓/↑ today / yesterday / any date, total usage | **OpenWrt** ubus JSON-RPC (LuCI/rpcd) + `nlbwmon`; **UPnP IGD** totals | Supported routers only |
| Usage history: today / yesterday / 7 d / 30 d / custom, daily + weekly charts, sessions with network type & Wi-Fi name, CSV export, clear | `NetworkStatsManager` (with Usage access) + app-recorded `TrafficStats` samples in SQLite | All phones |
| Live signal monitor: dBm, quality %, Excellent/Good/Fair/Weak, band, frequency, channel, link/tx/rx rate, live graph | `WifiInfo`, polled every 2 s only while the screen is open | All phones on Wi-Fi |
| Network & security: security type, gateway, IPv4/IPv6, DNS, Private DNS, frequency, status, recommendations | `WifiInfo.getCurrentSecurityType()` (Android 12+), `LinkProperties` | All phones |

\* MAC addresses of other devices are hidden from apps on Android 10+, so the scanner usually cannot show MAC or manufacturer. Router integration provides both.

### Which features need a supported router

| Router | Device list | Connect/disconnect history | Per-device usage | Total usage |
|---|---|---|---|---|
| **OpenWrt** (LuCI/rpcd) + `nlbwmon` | ✅ | ✅ | ✅ | ✅ |
| OpenWrt without `nlbwmon` | ✅ | ✅ | ❌ (app explains how to enable) | ✅ |
| **Any UPnP IGD router** (UPnP enabled) | ❌ | ❌ | ❌ | ✅ |
| Stock TP-Link / Netgear / ASUS / ISP / mesh routers | ❌ no public API | ❌ | ❌ | ✅ if UPnP is on |

Per-device daily figures are computed from the router's cumulative counters each time the app reads them (every minute while the router screen is open, and on launch). Usage before the first reading of a day is marked as partial.

### What the app deliberately does **not** do
* No `VpnService`, packet capture or traffic interception — of this phone or any other device.
* No background services or always-on polling. Everything stops when the relevant screen closes or the app goes to background.
* No ads, analytics, accounts or remote servers.

---

## Architecture

```
lib/
├── core/          theme, formatting, signal maths (pure)
├── data/
│   ├── db/        SQLite schema (sqflite)
│   ├── models/    immutable models
│   └── repositories/  speed tests, devices+events, usage samples, router counters, CounterMath
├── services/      native bridge (MethodChannel), speed test engine, network scanner, SSDP/UPnP,
│                  OpenWrt & UPnP IGD clients, OUI lookup, permissions, CSV reports
├── state/         ChangeNotifier controllers (provider): network, signal, speed, scanner, usage, router, settings
└── ui/            app shell, screens, reusable widgets (speedometer, charts, cards, device tiles)
android/app/src/main/kotlin/.../NativeNetworkBridge.kt   documented Android APIs only
```

* **State management:** `provider` + `ChangeNotifier`; every controller cancels timers/streams in `dispose()` and pauses on `AppLifecycleState.paused`.
* **Battery:** dashboard polling (2 s throughput, 10 s info) and signal polling (2 s) run only while visible and in foreground; usage samples once a minute while open; no background work.
* **Packages:** provider, sqflite, fl_chart, permission_handler, share_plus, path_provider, shared_preferences, intl, xml, material_ui — all current, actively maintained releases (checked on pub.dev, Dec 2026).

---

## Build

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release                    # test APK
flutter build appbundle --release              # for Google Play
```

### Release signing (required for Google Play)
Create an upload key and `android/key.properties` (both are git-ignored):

```bash
keytool -genkey -v -keystore ~/upload-keystore.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload
```
```properties
storePassword=...
keyPassword=...
keyAlias=upload
storeFile=/absolute/path/upload-keystore.jks
```
Without `key.properties`, release builds are signed with the debug key (installable for testing, **not** uploadable to Play).

---

## Google Play notes

* **Permissions requested:** location (only to read SSID/BSSID, foreground only, optional), Wi-Fi/network state, multicast, internet; Usage access is optional and granted by the user in Settings. No background location, no `NEARBY_WIFI_DEVICES`, no `QUERY_ALL_PACKAGES`, no `VpnService`.
* **Prominent disclosure:** onboarding explains location use before the system prompt; a consent dialog is shown before the first network scan.
* **Data safety form (suggested answers):** no data collected or shared by the developer; data processed on device only; IP address is visible to Cloudflare when running a speed test (disclose "App functionality", not shared with the developer). Users can delete all data in-app.
* **Privacy policy:** `PRIVACY_POLICY.md` (host it at a public URL for the Play listing) — also shown in-app.
* **Target SDK:** follows Flutter's default (API 36). Google has been introducing local-network access restrictions in newer Android versions; when raising `targetSdk`, re-check whether device scanning needs an additional permission.
* **Cleartext HTTP** is allowed because OpenWrt and UPnP endpoints on home routers are plain HTTP on the LAN; the speed test always uses HTTPS.

---

## Testing status

Automated (run in CI-style environment, all passing):
* unit tests for signal maths, formatting, usage ranges/buckets/weekly grouping, counter maths (resets, 32-bit wrap, day splits), OUI lookup, security advice;
* the **speed test engine against a real local HTTP server** (real transfers; server error, stalled server, unreachable server and cancel paths);
* a **live run of the same engine against speed.cloudflare.com** from the build machine (`dart run tool/live_speed_check.dart`) — this caught and fixed a real-world bug (Cloudflare sends two `Server-Timing` headers);
* the **OpenWrt client against a local ubus JSON-RPC server** (login failure, full read, router without nlbwmon, unsupported router, unreachable router) and the UPnP IGD client against a local SOAP server;
* SQLite repositories (device merge/new/left events, usage samples, router counters, clear history) using sqflite FFI;
* widget tests for dashboard states (Wi-Fi connected, disconnected, mobile data, weak signal, SSID hidden) and empty/error states.

**Not yet verified on physical hardware or an emulator.** Before Play release, test on real devices: Wi-Fi on/off, mobile data, weak signal, location/permission denied, Usage access on/off, scanning a home network, an OpenWrt router with nlbwmon, a UPnP router, app restart and background/foreground.
