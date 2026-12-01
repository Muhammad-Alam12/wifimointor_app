# WiFi Monitor — Privacy Policy

_Effective: December 2026_

WiFi Monitor ("the app") is a network utility for Android. It has **no accounts, no ads, no analytics SDKs and no tracking**. The developer operates no servers for the app.

## 1. Data stored on your device

| Data | Why | Where |
|---|---|---|
| Speed test results (speeds, ping, jitter, time, Wi-Fi name, test server) | Test history | Local SQLite database |
| Devices found on your local network (IP, name, manufacturer, MAC address only when Android or your router provides it, first/last seen) and appear/disappear events | Device list and history | Local database |
| This phone's data-usage totals with connection type and Wi-Fi name, recorded once a minute while the app is open | Usage history | Local database |
| Router traffic counters (only if you connect a router) | Router usage history | Local database |
| Router address and username (not the password) | Reconnecting | App preferences |

This data is **excluded from Android cloud backup and device transfer**. You can delete it at any time in **More › Delete all app data**, or by uninstalling the app.

## 2. Data sent off your device

* **Speed test** – the app downloads and uploads test data to Cloudflare's public speed test service (`speed.cloudflare.com`). As with any website, Cloudflare receives your IP address. Uploaded data is random bytes. Cloudflare's privacy policy: https://www.cloudflare.com/privacypolicy/
* **Router integration** – if you connect an OpenWrt router, your router address, username and password are sent **only to that router** on your local network. The password is kept in memory and is never stored.
* **Reports** – CSV reports are created only when you tap Export and are passed to the Android share sheet; you choose where they go.

Nothing else leaves your device.

## 3. Permissions

| Permission | Purpose |
|---|---|
| `ACCESS_FINE_LOCATION` / `ACCESS_COARSE_LOCATION` | Android only reveals the Wi-Fi network name (SSID) and access-point ID (BSSID) to apps holding location permission. The app uses it **only** for that and never reads GPS/location. Optional. |
| `ACCESS_WIFI_STATE`, `ACCESS_NETWORK_STATE` | Signal strength, frequency, link speed, security type, IP, gateway, DNS and connection status. |
| `CHANGE_WIFI_MULTICAST_STATE` | Receive UPnP/SSDP replies during a device scan you start. |
| `INTERNET` | Speed test, router API, local device discovery. |
| `PACKAGE_USAGE_STATS` (Usage access, granted by you in system Settings) | Show this phone's Wi-Fi and mobile data usage history from Android's NetworkStatsManager. Device-wide totals only; no per-app or per-site data is read. Optional. |

The app does **not** use `VpnService`, does not capture packets and does not read, intercept or redirect any traffic of this phone or of other devices.

## 4. Local network scanning

Device discovery runs only when you tap **Scan**, only on the Wi-Fi network you are connected to, and only after you confirm you own or are allowed to scan that network. It checks which local addresses respond on a few common ports and listens for devices that announce themselves (UPnP). It does not capture traffic.

## 5. Children

The app is a general-audience network utility and is not directed at children.

## 6. Changes and contact

Changes will be published with app updates and on this page. Contact: the developer email shown on the app's Google Play listing.
