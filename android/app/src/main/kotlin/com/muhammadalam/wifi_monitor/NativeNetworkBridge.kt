package com.muhammadalam.wifi_monitor

import android.app.Activity
import android.app.AppOpsManager
import android.app.usage.NetworkStats
import android.app.usage.NetworkStatsManager
import android.content.Context
import android.content.Intent
import android.location.LocationManager
import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.NetworkCapabilities
import android.net.TrafficStats
import android.net.Uri
import android.net.wifi.WifiInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.os.SystemClock
import android.provider.Settings
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.net.Inet4Address
import java.net.Inet6Address
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/**
 * Native bridge exposing only Android-supported, documented APIs.
 * Nothing here inspects other apps' or other devices' traffic.
 */
class NativeNetworkBridge(
    private val context: Context,
    private val activity: Activity,
) : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL = "wifi_monitor/native"
    }

    private val executor: ExecutorService = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var multicastLock: WifiManager.MulticastLock? = null

    private val connectivity: ConnectivityManager
        get() = context.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
    private val wifi: WifiManager
        get() = context.applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getNetworkInfo" -> runAsync(result) { networkInfo() }
            "getTrafficTotals" -> runAsync(result) { trafficTotals() }
            "hasUsageAccess" -> result.success(hasUsageAccess())
            "queryUsage" -> {
                val bounds = (call.argument<List<Number>>("boundaries") ?: emptyList()).map { it.toLong() }
                runAsync(result) { usageBuckets(bounds) }
            }
            "readArpTable" -> runAsync(result) { readArp() }
            "acquireMulticastLock" -> {
                try {
                    if (multicastLock == null) {
                        multicastLock = wifi.createMulticastLock("wifi_monitor_discovery").apply {
                            setReferenceCounted(false)
                        }
                    }
                    multicastLock?.acquire()
                    result.success(true)
                } catch (e: Exception) {
                    result.success(false)
                }
            }
            "releaseMulticastLock" -> {
                releaseMulticast()
                result.success(true)
            }
            "openUsageAccessSettings" -> openSettings(Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS).apply {
                data = Uri.fromParts("package", context.packageName, null)
            }, Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS), result)
            "openLocationSettings" -> openSettings(Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS), null, result)
            "openWifiSettings" -> openSettings(Intent(Settings.ACTION_WIFI_SETTINGS), null, result)
            "openAppSettings" -> openSettings(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                data = Uri.fromParts("package", context.packageName, null)
            }, null, result)
            else -> result.notImplemented()
        }
    }

    fun dispose() {
        releaseMulticast()
        executor.shutdownNow()
    }

    private fun releaseMulticast() {
        try {
            if (multicastLock?.isHeld == true) multicastLock?.release()
        } catch (_: Exception) {
        }
    }

    private fun runAsync(result: MethodChannel.Result, block: () -> Any?) {
        executor.execute {
            try {
                val value = block()
                main.post { result.success(value) }
            } catch (e: SecurityException) {
                main.post { result.error("SECURITY", e.message, null) }
            } catch (e: Exception) {
                main.post { result.error("NATIVE_ERROR", e.message, null) }
            }
        }
    }

    private fun openSettings(intent: Intent, fallback: Intent?, result: MethodChannel.Result) {
        try {
            activity.startActivity(intent)
            result.success(true)
        } catch (e: Exception) {
            try {
                if (fallback != null) {
                    activity.startActivity(fallback)
                    result.success(true)
                } else result.success(false)
            } catch (_: Exception) {
                result.success(false)
            }
        }
    }

    // ---------------------------------------------------------------- network info

    private fun isLocationEnabled(): Boolean {
        val lm = context.getSystemService(Context.LOCATION_SERVICE) as LocationManager
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            lm.isLocationEnabled
        } else {
            @Suppress("DEPRECATION")
            Settings.Secure.getInt(context.contentResolver, Settings.Secure.LOCATION_MODE, 0) != 0
        }
    }

    @Suppress("DEPRECATION")
    private fun networkInfo(): Map<String, Any?> {
        val out = HashMap<String, Any?>()
        val cm = connectivity
        val network = cm.activeNetwork
        val caps: NetworkCapabilities? = network?.let { cm.getNetworkCapabilities(it) }
        val lp: LinkProperties? = network?.let { cm.getLinkProperties(it) }

        out["sdkInt"] = Build.VERSION.SDK_INT
        out["wifiEnabled"] = try { wifi.isWifiEnabled } catch (_: Exception) { null }
        out["locationEnabled"] = isLocationEnabled()
        out["connected"] = network != null && caps != null
        out["transport"] = when {
            caps == null -> "none"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN) -> "vpn"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "wifi"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "cellular"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> "ethernet"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_BLUETOOTH) -> "bluetooth"
            else -> "other"
        }
        // When a VPN is active, also report whether the underlying network is Wi-Fi.
        var wifiUnderlying = caps?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true
        if (!wifiUnderlying) {
            for (n in cm.allNetworks) {
                val c = cm.getNetworkCapabilities(n) ?: continue
                if (c.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)) {
                    wifiUnderlying = true; break
                }
            }
        }
        out["onWifi"] = wifiUnderlying
        out["internetCapable"] = caps?.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) == true
        out["internetValidated"] = caps?.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED) == true
        out["metered"] = caps?.let { !it.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED) }
        out["estDownKbps"] = caps?.linkDownstreamBandwidthKbps
        out["estUpKbps"] = caps?.linkUpstreamBandwidthKbps

        // Link properties of the active network.
        if (lp != null) {
            out["interfaceName"] = lp.interfaceName
            val v4 = lp.linkAddresses.firstOrNull { it.address is Inet4Address }
            out["ipv4"] = v4?.address?.hostAddress
            out["prefixLength"] = v4?.prefixLength
            out["ipv6"] = lp.linkAddresses.filter { it.address is Inet6Address }
                .mapNotNull { it.address.hostAddress?.substringBefore('%') }
            val gw = lp.routes.firstOrNull { it.isDefaultRoute && it.gateway is Inet4Address }?.gateway
                ?: lp.routes.firstOrNull { it.isDefaultRoute && it.gateway != null }?.gateway
            out["gateway"] = gw?.hostAddress?.substringBefore('%')
            out["dnsServers"] = lp.dnsServers.mapNotNull { it.hostAddress?.substringBefore('%') }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                out["privateDnsActive"] = lp.isPrivateDnsActive
                out["privateDnsServer"] = lp.privateDnsServerName
            }
            out["domains"] = lp.domains
        }

        // Wi-Fi link details (only meaningful when connected to Wi-Fi).
        if (wifiUnderlying) {
            val info: WifiInfo? = try { wifi.connectionInfo } catch (_: Exception) { null }
            if (info != null) {
                val rawSsid = info.ssid
                val ssid = rawSsid?.removeSurrounding("\"")
                out["ssid"] = if (ssid == null || ssid == WifiManager.UNKNOWN_SSID || ssid == "<unknown ssid>") null else ssid
                val bssid = info.bssid
                out["bssid"] = if (bssid == null || bssid == "02:00:00:00:00:00") null else bssid
                out["rssi"] = if (info.rssi <= -127) null else info.rssi
                out["frequency"] = if (info.frequency > 0) info.frequency else null
                out["linkSpeedMbps"] = if (info.linkSpeed > 0) info.linkSpeed else null
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    out["txLinkSpeedMbps"] = if (info.txLinkSpeedMbps > 0) info.txLinkSpeedMbps else null
                    out["rxLinkSpeedMbps"] = if (info.rxLinkSpeedMbps > 0) info.rxLinkSpeedMbps else null
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    out["wifiStandard"] = when (info.wifiStandard) {
                        1 -> "802.11a/b/g"
                        4 -> "Wi-Fi 4 (802.11n)"
                        5 -> "Wi-Fi 5 (802.11ac)"
                        6 -> "Wi-Fi 6 (802.11ax)"
                        7 -> "802.11ad"
                        8 -> "Wi-Fi 7 (802.11be)"
                        else -> null
                    }
                    out["maxTxLinkSpeedMbps"] = info.maxSupportedTxLinkSpeedMbps.takeIf { it > 0 }
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    out["securityType"] = securityName(info.currentSecurityType)
                }
                if (out["ipv4"] == null) {
                    val ip = info.ipAddress
                    if (ip != 0) {
                        out["ipv4"] = "${ip and 0xff}.${ip shr 8 and 0xff}.${ip shr 16 and 0xff}.${ip shr 24 and 0xff}"
                    }
                }
            }
            if (out["gateway"] == null) {
                try {
                    val g = wifi.dhcpInfo?.gateway ?: 0
                    if (g != 0) out["gateway"] = "${g and 0xff}.${g shr 8 and 0xff}.${g shr 16 and 0xff}.${g shr 24 and 0xff}"
                } catch (_: Exception) {
                }
            }
        }
        return out
    }

    private fun securityName(type: Int): String? = when (type) {
        0 -> "Open (no password)"
        1 -> "WEP"
        2 -> "WPA/WPA2-Personal"
        3 -> "WPA/WPA2-Enterprise"
        4 -> "WPA3-Personal (SAE)"
        5 -> "WPA3-Enterprise 192-bit"
        6 -> "Enhanced Open (OWE)"
        7 -> "WAPI-PSK"
        8 -> "WAPI-Certificate"
        9 -> "WPA3-Enterprise"
        10 -> "Passpoint (OSU)"
        11 -> "Passpoint R1/R2"
        12 -> "Passpoint R3"
        13 -> "DPP (Easy Connect)"
        else -> null
    }

    // ---------------------------------------------------------------- traffic

    private fun trafficTotals(): Map<String, Any?> {
        fun valid(v: Long): Long? = if (v == TrafficStats.UNSUPPORTED.toLong() || v < 0) null else v
        return mapOf(
            "totalRx" to valid(TrafficStats.getTotalRxBytes()),
            "totalTx" to valid(TrafficStats.getTotalTxBytes()),
            "mobileRx" to valid(TrafficStats.getMobileRxBytes()),
            "mobileTx" to valid(TrafficStats.getMobileTxBytes()),
            "elapsedMs" to SystemClock.elapsedRealtime(),
            "wallMs" to System.currentTimeMillis(),
        )
    }

    private fun hasUsageAccess(): Boolean {
        return try {
            val ops = context.getSystemService(Context.APP_OPS_SERVICE) as AppOpsManager
            val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                ops.unsafeCheckOpNoThrow(AppOpsManager.OPSTR_GET_USAGE_STATS, Process.myUid(), context.packageName)
            } else {
                @Suppress("DEPRECATION")
                ops.checkOpNoThrow(AppOpsManager.OPSTR_GET_USAGE_STATS, Process.myUid(), context.packageName)
            }
            mode == AppOpsManager.MODE_ALLOWED
        } catch (_: Exception) {
            false
        }
    }

    /**
     * Device-wide usage for each [bounds[i], bounds[i+1]) interval from Android's NetworkStatsManager.
     * Requires the user to grant Usage Access. Mobile figures may be
     * unavailable on some devices/Android versions without a subscriber id.
     */
    private fun usageBuckets(bounds: List<Long>): Map<String, Any?> {
        if (!hasUsageAccess()) throw SecurityException("Usage access not granted")
        val nsm = context.getSystemService(Context.NETWORK_STATS_SERVICE) as NetworkStatsManager
        val buckets = ArrayList<Map<String, Any?>>()
        var mobileSupported = true
        for (i in 0 until bounds.size - 1) {
            val s = bounds[i]
            val e = bounds[i + 1]
            val w = summary(nsm, ConnectivityManager.TYPE_WIFI, s, e)
            val m = if (mobileSupported) {
                try {
                    summary(nsm, ConnectivityManager.TYPE_MOBILE, s, e)
                } catch (_: Exception) {
                    mobileSupported = false; null
                }
            } else null
            buckets.add(
                mapOf(
                    "start" to s, "end" to e,
                    "wifiRx" to (w?.first ?: 0L), "wifiTx" to (w?.second ?: 0L),
                    "mobileRx" to m?.first, "mobileTx" to m?.second,
                )
            )
        }
        return mapOf("buckets" to buckets, "mobileSupported" to mobileSupported)
    }

    @Suppress("DEPRECATION")
    private fun summary(nsm: NetworkStatsManager, type: Int, start: Long, end: Long): Pair<Long, Long>? {
        val bucket: NetworkStats.Bucket = nsm.querySummaryForDevice(type, null, start, end) ?: return null
        return Pair(bucket.rxBytes, bucket.txBytes)
    }

    // ---------------------------------------------------------------- neighbours

    /**
     * Reads the kernel ARP cache. Android 10+ normally blocks this for apps;
     * in that case an "unavailable" flag is returned instead of failing.
     */
    private fun readArp(): Map<String, Any?> {
        val entries = ArrayList<Map<String, String>>()
        return try {
            val lines = File("/proc/net/arp").readLines()
            for (line in lines.drop(1)) {
                val p = line.trim().split(Regex("\\s+"))
                if (p.size >= 6) {
                    val mac = p[3]
                    if (mac != "00:00:00:00:00:00") {
                        entries.add(mapOf("ip" to p[0], "mac" to mac, "device" to p[5], "flags" to p[2]))
                    }
                }
            }
            mapOf("available" to true, "entries" to entries)
        } catch (e: Exception) {
            mapOf("available" to false, "entries" to entries, "reason" to (e.message ?: "restricted"))
        }
    }
}
