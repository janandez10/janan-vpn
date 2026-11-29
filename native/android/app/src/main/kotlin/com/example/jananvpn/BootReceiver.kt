package com.example.jananvpn

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.VpnService
import android.os.Build

class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_BOOT_COMPLETED) return
        val flutterPrefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        if (!flutterPrefs.getBoolean("flutter.autoConnect", false)) return
        val last = context.getSharedPreferences("janan_native", Context.MODE_PRIVATE)
            .getString("last_request", null) ?: return
        if (VpnService.prepare(context) != null) return
        val start = Intent(context, JananVpnService::class.java)
            .setAction(JananVpnService.ACTION_START)
            .putExtra(JananVpnService.EXTRA_CONFIG, last)
        if (Build.VERSION.SDK_INT >= 26) context.startForegroundService(start) else context.startService(start)
    }
}
