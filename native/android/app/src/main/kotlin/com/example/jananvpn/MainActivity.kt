package com.example.jananvpn

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.net.VpnService
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.File
import java.net.Inet4Address
import java.net.NetworkInterface

class MainActivity : FlutterActivity() {
    private val requestVpn = 4711
    private val requestNotifications = 4712
    private var pendingPrepare: MethodChannel.Result? = null
    private var share: ProxyShare? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        EventChannel(messenger, "com.example.jananvpn/events").setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                VpnBridge.attach(events)
            }

            override fun onCancel(arguments: Any?) {
                VpnBridge.detach()
            }
        })
        MethodChannel(messenger, "com.example.jananvpn/vpn").setMethodCallHandler { call, result ->
            handle(call, result)
        }
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "prepare" -> {
                askNotificationPermission()
                val intent = VpnService.prepare(this)
                if (intent == null) {
                    result.success(true)
                } else {
                    pendingPrepare = result
                    startActivityForResult(intent, requestVpn)
                }
            }
            "start" -> startVpn(call, result)
            "stop" -> {
                if (JananVpnService.running) {
                    startService(Intent(this, JananVpnService::class.java).setAction(JananVpnService.ACTION_STOP))
                }
                result.success(null)
            }
            "isOnline" -> result.success(isOnline())
            "hwid" -> {
                val id = Settings.Secure.getString(contentResolver, Settings.Secure.ANDROID_ID)
                result.success(id ?: "UNKNOWN")
            }
            "installedApps" -> loadApps(result)
            "startShare" -> {
                val port = call.argument<Int>("port") ?: 8282
                try {
                    share?.stop()
                    val s = ProxyShare(port)
                    s.start()
                    share = s
                    result.success("${hotspotIp() ?: "192.168.43.1"}:$port")
                } catch (e: Exception) {
                    result.error("share_failed", e.message, null)
                }
            }
            "stopShare" -> {
                share?.stop()
                share = null
                result.success(null)
            }
            "openHotspotSettings" -> {
                try {
                    startActivity(Intent("android.settings.TETHER_SETTINGS"))
                } catch (_: Exception) {
                    startActivity(Intent(Settings.ACTION_WIRELESS_SETTINGS))
                }
                result.success(null)
            }
            "canInstallPackages" -> {
                val can = if (Build.VERSION.SDK_INT >= 26) packageManager.canRequestPackageInstalls() else true
                result.success(can)
            }
            "requestInstallPermission" -> {
                if (Build.VERSION.SDK_INT >= 26) {
                    startActivity(
                        Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName"))
                            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    )
                }
                result.success(null)
            }
            "installApk" -> {
                try {
                    val path = call.argument<String>("path")
                        ?: return result.error("bad_args", "Missing path", null)
                    val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", File(path))
                    val intent = Intent(Intent.ACTION_VIEW).apply {
                        setDataAndType(uri, "application/vnd.android.package-archive")
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    }
                    startActivity(intent)
                    result.success(null)
                } catch (e: Exception) {
                    result.error("install_failed", e.message, null)
                }
            }
            else -> result.notImplemented()
        }
    }

    @Suppress("UNCHECKED_CAST")
    private fun startVpn(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<Any?, Any?>
        if (args == null) {
            result.error("bad_args", "Missing config", null)
            return
        }
        val json = JSONObject(args).toString()
        getSharedPreferences("janan_native", MODE_PRIVATE).edit().putString("last_request", json).apply()
        val intent = Intent(this, JananVpnService::class.java)
            .setAction(JananVpnService.ACTION_START)
            .putExtra(JananVpnService.EXTRA_CONFIG, json)
        if (Build.VERSION.SDK_INT >= 26) startForegroundService(intent) else startService(intent)
        result.success(null)
    }

    private fun loadApps(result: MethodChannel.Result) {
        Thread {
            val pm = packageManager
            val list = pm.getInstalledApplications(0)
                .filter { it.packageName != packageName && pm.getLaunchIntentForPackage(it.packageName) != null }
                .map { mapOf("package" to it.packageName, "label" to pm.getApplicationLabel(it).toString()) }
                .sortedBy { (it["label"] as String).lowercase() }
            runOnUiThread { result.success(list) }
        }.start()
    }

    private fun askNotificationPermission() {
        if (Build.VERSION.SDK_INT >= 33 &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), requestNotifications)
        }
    }

    @Suppress("DEPRECATION")
    private fun isOnline(): Boolean {
        val cm = getSystemService(CONNECTIVITY_SERVICE) as android.net.ConnectivityManager
        if (Build.VERSION.SDK_INT < 23) return cm.activeNetworkInfo?.isConnected == true
        val caps = cm.getNetworkCapabilities(cm.activeNetwork) ?: return false
        return caps.hasTransport(android.net.NetworkCapabilities.TRANSPORT_WIFI) ||
            caps.hasTransport(android.net.NetworkCapabilities.TRANSPORT_CELLULAR) ||
            caps.hasTransport(android.net.NetworkCapabilities.TRANSPORT_ETHERNET)
    }

    private fun hotspotIp(): String? {
        return try {
            val found = NetworkInterface.getNetworkInterfaces().toList()
                .filter { it.isUp && !it.isLoopback }
                .flatMap { ni ->
                    ni.inetAddresses.toList()
                        .filter { it is Inet4Address && !it.isLoopbackAddress }
                        .map { ni.name to (it.hostAddress ?: "") }
                }
            val pick = found.firstOrNull { it.first.startsWith("ap") || it.first.startsWith("swlan") }
                ?: found.firstOrNull { it.first.startsWith("wlan") }
                ?: found.firstOrNull { !it.first.startsWith("tun") && !it.first.startsWith("rmnet") }
            pick?.second?.ifEmpty { null }
        } catch (_: Exception) {
            null
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == requestVpn) {
            pendingPrepare?.success(resultCode == Activity.RESULT_OK)
            pendingPrepare = null
        }
    }

    override fun onDestroy() {
        share?.stop()
        share = null
        super.onDestroy()
    }
}
