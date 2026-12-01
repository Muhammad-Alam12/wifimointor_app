package com.muhammadalam.wifi_monitor

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Hosts the Flutter UI and registers the native bridge used for information
 * that Flutter plugins do not expose (Wi-Fi link details, traffic counters,
 * Android NetworkStatsManager history, multicast lock).
 */
class MainActivity : FlutterActivity() {
    private var bridge: NativeNetworkBridge? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val b = NativeNetworkBridge(applicationContext, this)
        bridge = b
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, NativeNetworkBridge.CHANNEL)
            .setMethodCallHandler(b)
    }

    override fun onDestroy() {
        bridge?.dispose()
        bridge = null
        super.onDestroy()
    }
}
