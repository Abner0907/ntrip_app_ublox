package com.f9pntrip.f9p_ntrip_console

import android.Manifest
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.MacAddress
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.wifi.ScanResult
import android.net.wifi.WifiConfiguration
import android.net.wifi.WifiManager
import android.net.wifi.WifiNetworkSpecifier
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val WIFI_CHANNEL = "com.f9pntrip.f9p_ntrip_console/wifi_scanner"
        private const val REQ_WIFI_PERMS = 4091
    }

    private var pendingResult: MethodChannel.Result? = null
    private var activeNetworkCallback: ConnectivityManager.NetworkCallback? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, WIFI_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "scanWifi" -> handleScanWifi(result)
                    "connectWifi" -> {
                        val ssid = call.argument<String>("ssid") ?: ""
                        val bssid = call.argument<String>("bssid") ?: ""
                        val password = call.argument<String>("password") ?: ""
                        val security = call.argument<String>("security") ?: "Open"
                        val bindBssid = call.argument<Boolean>("bindBssid") ?: false
                        handleConnectWifi(ssid, bssid, password, security, bindBssid, result)
                    }
                    "disconnectWifi" -> handleDisconnectWifi(result)
                    else -> result.notImplemented()
                }
            }
    }

    private fun requiredPermissions(): Array<String> {
        val perms = mutableListOf(Manifest.permission.ACCESS_FINE_LOCATION)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            perms.add(Manifest.permission.NEARBY_WIFI_DEVICES)
        }
        return perms.toTypedArray()
    }

    private fun hasAllPermissions(): Boolean {
        return requiredPermissions().all { perm ->
            ContextCompat.checkSelfPermission(this, perm) == PackageManager.PERMISSION_GRANTED
        }
    }

    private fun handleScanWifi(result: MethodChannel.Result) {
        if (!hasAllPermissions()) {
            if (pendingResult != null) {
                result.error("BUSY", "Permission request already in progress", null)
                return
            }
            pendingResult = result
            ActivityCompat.requestPermissions(this, requiredPermissions(), REQ_WIFI_PERMS)
            return
        }
        performWifiScan(result)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_WIFI_PERMS) {
            val res = pendingResult
            pendingResult = null
            if (res == null) return
            if (hasAllPermissions()) {
                performWifiScan(res)
            } else {
                res.error(
                    "PERMISSION_DENIED",
                    "Location / Nearby Wi-Fi permission is required to scan Wi-Fi networks on Android",
                    null
                )
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun performWifiScan(result: MethodChannel.Result) {
        val wifiManager = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
        if (wifiManager == null) {
            result.error("NO_WIFI", "Wi-Fi service unavailable on this device", null)
            return
        }
        if (!wifiManager.isWifiEnabled) {
            result.error("WIFI_DISABLED", "Wi-Fi is currently turned off", null)
            return
        }

        val handler = Handler(Looper.getMainLooper())
        var completed = false

        fun finishWithResults() {
            if (completed) return
            completed = true
            try {
                val activeBssid = try {
                    wifiManager.connectionInfo?.bssid?.uppercase() ?: ""
                } catch (_: SecurityException) {
                    ""
                }
                val list = wifiManager.scanResults.map { sr ->
                    scanResultToMap(sr, activeBssid)
                }
                result.success(list)
            } catch (e: SecurityException) {
                result.error("PERMISSION_DENIED", e.message, null)
            } catch (e: Exception) {
                result.error("SCAN_ERROR", e.message, null)
            }
        }

        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context?, intent: Intent?) {
                try {
                    unregisterReceiver(this)
                } catch (_: Exception) {}
                finishWithResults()
            }
        }

        val filter = IntentFilter(WifiManager.SCAN_RESULTS_AVAILABLE_ACTION)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            registerReceiver(receiver, filter)
        }

        val started = try {
            wifiManager.startScan()
        } catch (_: Exception) {
            false
        }

        // Wait up to 3.5s for fresh scan broadcast; if throttled, return cached scanResults promptly
        val timeoutMs = if (started) 3500L else 300L
        handler.postDelayed({
            try {
                unregisterReceiver(receiver)
            } catch (_: Exception) {}
            finishWithResults()
        }, timeoutMs)
    }

    @Suppress("DEPRECATION")
    private fun scanResultToMap(sr: ScanResult, activeBssid: String): Map<String, Any> {
        val rawSsid = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            sr.wifiSsid?.toString()?.trim('"') ?: sr.SSID ?: ""
        } else {
            sr.SSID ?: ""
        }
        val bssid = (sr.BSSID ?: "").uppercase()
        val freq = sr.frequency
        val chan = frequencyToChannel(freq)
        val rssi = sr.level
        val signalPct = ((rssi + 100) * 2).coerceIn(0, 100)
        val caps = sr.capabilities ?: ""
        val security = parseCapabilities(caps)
        val wpsPbcActive = hasActiveWpsSelectedRegistrar(sr, caps)
        return mapOf(
            "ssid" to rawSsid,
            "bssid" to bssid,
            "rssiDbm" to rssi,
            "signalPercent" to signalPct,
            "channel" to chan,
            "frequencyMhz" to freq,
            "security" to security,
            "inUse" to (activeBssid.isNotEmpty() && bssid == activeBssid),
            "wpsPbcActive" to wpsPbcActive
        )
    }

    private fun hasActiveWpsSelectedRegistrar(sr: ScanResult, caps: String): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            try {
                for (ie in sr.informationElements) {
                    // Vendor Specific IE (221) with Microsoft/WFA WPS OUI 00:50:F2:04
                    if (ie.id == 221) {
                        val buf = ie.bytes
                        val data = ByteArray(buf.remaining())
                        buf.get(data)
                        if (data.size >= 8 &&
                            (data[0].toInt() and 0xFF) == 0x00 &&
                            (data[1].toInt() and 0xFF) == 0x50 &&
                            (data[2].toInt() and 0xFF) == 0xF2 &&
                            (data[3].toInt() and 0xFF) == 0x04
                        ) {
                            var off = 4
                            while (off + 4 <= data.size) {
                                val attrType = ((data[off].toInt() and 0xFF) shl 8) or
                                    (data[off + 1].toInt() and 0xFF)
                                val attrLen = ((data[off + 2].toInt() and 0xFF) shl 8) or
                                    (data[off + 3].toInt() and 0xFF)
                                off += 4
                                if (off + attrLen > data.size) break
                                // 0x1041 = Selected Registrar (1 byte: 0x01 means WPS PBC/PIN active!)
                                if (attrType == 0x1041 && attrLen >= 1 && (data[off].toInt() and 0xFF) == 0x01) {
                                    return true
                                }
                                off += attrLen
                            }
                        }
                    }
                }
                return false
            } catch (_: Exception) {}
        }
        return caps.uppercase().contains("[WPS]")
    }

    private fun frequencyToChannel(freqMhz: Int): Int {
        return when {
            freqMhz == 2484 -> 14
            freqMhz in 2412..2472 -> (freqMhz - 2407) / 5
            freqMhz in 5180..5885 -> (freqMhz - 5000) / 5
            freqMhz in 5955..7115 -> (freqMhz - 5950) / 5
            else -> 0
        }
    }

    private fun parseCapabilities(caps: String): String {
        val upper = caps.uppercase()
        val tags = mutableListOf<String>()
        if (upper.contains("SAE") || upper.contains("WPA3")) tags.add("WPA3")
        if (upper.contains("WPA2") || upper.contains("RSN")) tags.add("WPA2")
        if (upper.contains("WPA-") || upper.contains("[WPA]")) tags.add("WPA")
        if (upper.contains("WEP")) tags.add("WEP")
        return if (tags.isEmpty()) "Open" else tags.joinToString("/")
    }

    private fun handleDisconnectWifi(result: MethodChannel.Result) {
        val cm = applicationContext.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
        if (cm != null) {
            activeNetworkCallback?.let { cb ->
                try {
                    cm.unregisterNetworkCallback(cb)
                } catch (_: Exception) {}
                activeNetworkCallback = null
            }
            try {
                cm.bindProcessToNetwork(null)
            } catch (_: Exception) {}
        }
        result.success(true)
    }

    @Suppress("DEPRECATION")
    private fun handleConnectWifi(
        ssid: String,
        bssid: String,
        password: String,
        security: String,
        bindBssid: Boolean,
        result: MethodChannel.Result
    ) {
        if (ssid.isEmpty()) {
            result.error("INVALID_SSID", "SSID cannot be empty", null)
            return
        }

        val cm = applicationContext.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
        if (cm == null) {
            result.error("NO_CONNECTIVITY", "ConnectivityManager unavailable", null)
            return
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            // Release any previous bound callback first
            activeNetworkCallback?.let { cb ->
                try {
                    cm.unregisterNetworkCallback(cb)
                } catch (_: Exception) {}
                activeNetworkCallback = null
            }

            val specBuilder = WifiNetworkSpecifier.Builder().setSsid(ssid)
            if (bindBssid && bssid.isNotEmpty()) {
                try {
                    specBuilder.setBssid(MacAddress.fromString(bssid))
                } catch (_: Exception) {}
            }
            val secUpper = security.uppercase()
            if (password.isNotEmpty()) {
                if (secUpper.contains("WPA3") && !secUpper.contains("WPA2")) {
                    specBuilder.setWpa3Passphrase(password)
                } else {
                    specBuilder.setWpa2Passphrase(password)
                }
            }

            val request = NetworkRequest.Builder()
                .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
                .setNetworkSpecifier(specBuilder.build())
                .build()

            val handler = Handler(Looper.getMainLooper())
            var replied = false

            val callback = object : ConnectivityManager.NetworkCallback() {
                override fun onAvailable(network: Network) {
                    cm.bindProcessToNetwork(network)
                    if (!replied) {
                        replied = true
                        handler.post { result.success(true) }
                    }
                }

                override fun onUnavailable() {
                    if (!replied) {
                        replied = true
                        handler.post {
                            result.error(
                                "CONNECT_FAILED",
                                "Failed to connect to $ssid (cancelled or wrong password)",
                                null
                            )
                        }
                    }
                }

                override fun onLost(network: Network) {
                    cm.bindProcessToNetwork(null)
                }
            }

            activeNetworkCallback = callback
            try {
                cm.requestNetwork(request, callback, 20000)
            } catch (e: Exception) {
                if (!replied) {
                    replied = true
                    result.error("CONNECT_ERROR", e.message, null)
                }
            }
        } else {
            val wifiManager = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
            if (wifiManager == null) {
                result.error("NO_WIFI", "Wi-Fi service unavailable", null)
                return
            }
            val conf = WifiConfiguration().apply {
                SSID = "\"$ssid\""
                if (bindBssid && bssid.isNotEmpty()) {
                    BSSID = bssid
                }
                if (password.isEmpty()) {
                    allowedKeyManagement.set(WifiConfiguration.KeyMgmt.NONE)
                } else {
                    preSharedKey = "\"$password\""
                }
            }
            val netId = wifiManager.addNetwork(conf)
            if (netId == -1) {
                result.error("CONNECT_FAILED", "Failed to add Wi-Fi configuration for $ssid", null)
                return
            }
            wifiManager.disconnect()
            wifiManager.enableNetwork(netId, true)
            wifiManager.reconnect()
            result.success(true)
        }
    }
}
