package com.example.jananvpn

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.VpnService
import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService

class VpnTileService : TileService() {
    override fun onStartListening() {
        refresh()
    }

    override fun onClick() {
        if (JananVpnService.running) {
            startService(Intent(this, JananVpnService::class.java).setAction(JananVpnService.ACTION_STOP))
            return
        }
        val last = getSharedPreferences("janan_native", Context.MODE_PRIVATE).getString("last_request", null)
        if (last != null && VpnService.prepare(this) == null) {
            val start = Intent(this, JananVpnService::class.java)
                .setAction(JananVpnService.ACTION_START)
                .putExtra(JananVpnService.EXTRA_CONFIG, last)
            if (Build.VERSION.SDK_INT >= 26) startForegroundService(start) else startService(start)
        } else {
            openApp()
        }
    }

    @Suppress("DEPRECATION")
    private fun openApp() {
        val launch = packageManager.getLaunchIntentForPackage(packageName) ?: return
        launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        if (Build.VERSION.SDK_INT >= 34) {
            val pi = PendingIntent.getActivity(this, 0, launch, PendingIntent.FLAG_IMMUTABLE)
            startActivityAndCollapse(pi)
        } else {
            startActivityAndCollapse(launch)
        }
    }

    private fun refresh() {
        qsTile?.let {
            it.state = if (JananVpnService.running) Tile.STATE_ACTIVE else Tile.STATE_INACTIVE
            it.label = "Janan VPN"
            it.updateTile()
        }
    }
}
