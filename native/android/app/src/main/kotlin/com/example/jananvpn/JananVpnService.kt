package com.example.jananvpn

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.net.TrafficStats
import android.net.VpnService
import android.os.Build
import android.os.ParcelFileDescriptor
import android.os.PowerManager
import android.os.Process
import java.util.Locale
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledExecutorService
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.TimeUnit

class JananVpnService : VpnService() {
    companion object {
        const val ACTION_START = "com.example.jananvpn.START"
        const val ACTION_STOP = "com.example.jananvpn.STOP"
        const val EXTRA_CONFIG = "config"
        private const val CHANNEL_ID = "janan_vpn_status"
        private const val NOTIFICATION_ID = 7
        private const val TUN_ADDRESS = "172.19.0.1"

        @Volatile
        var running = false
    }

    private val worker = Executors.newSingleThreadExecutor()
    private val scheduler: ScheduledExecutorService = Executors.newSingleThreadScheduledExecutor()
    private val engine: CoreEngine = EngineFactory.create()
    private val lock = Any()
    private var statsTask: ScheduledFuture<*>? = null
    private var tun: ParcelFileDescriptor? = null
    private var request: VpnRequest? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private var baseDown = 0L
    private var baseUp = 0L
    private var lastDown = 0L
    private var lastUp = 0L
    private var tick = 0

    @Volatile
    private var userStopped = false

    @Volatile
    private var generation = 0

    override fun onCreate() {
        super.onCreate()
        if (Build.VERSION.SDK_INT >= 26) {
            val nm = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
            nm.createNotificationChannel(
                NotificationChannel(CHANNEL_ID, "VPN status", NotificationManager.IMPORTANCE_LOW)
            )
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_START -> {
                val json = intent.getStringExtra(EXTRA_CONFIG)
                if (json == null) {
                    stopSelf()
                    return START_NOT_STICKY
                }
                val req = try {
                    VpnRequest.fromJson(json)
                } catch (e: Exception) {
                    VpnBridge.emitState("error", "Bad config: ${e.message}")
                    stopSelf()
                    return START_NOT_STICKY
                }
                request = req
                userStopped = false
                running = true
                showForeground(req.title, "Connecting...")
                val gen = ++generation
                worker.execute { connectLoop(req, gen) }
            }
            ACTION_STOP -> {
                userStopped = true
                generation++
                Thread { teardown() }.start()
            }
            else -> stopSelf()
        }
        return START_NOT_STICKY
    }

    private fun connectLoop(req: VpnRequest, gen: Int) {
        if (!engine.available) {
            fail("Core engine is not installed in this build yet" + (engine.unavailableReason?.let { " ($it)" } ?: ""))
            return
        }
        var attempt = 0
        while (gen == generation && !userStopped) {
            VpnBridge.emitState("connecting", if (attempt == 0) "Preparing tunnel" else "Reconnecting (attempt $attempt)")
            updateNotification(req.title, if (attempt == 0) "Connecting..." else "Reconnecting...")
            val error = tryConnect(req, gen) ?: return
            if (!req.retry) {
                fail(error)
                return
            }
            attempt++
            val wait = minOf(30, 1 shl minOf(attempt, 5))
            VpnBridge.emitState("connecting", "$error - retry in ${wait}s")
            for (i in 0 until wait) {
                if (gen != generation || userStopped) return
                Thread.sleep(1000)
            }
        }
    }

    private fun tryConnect(req: VpnRequest, gen: Int): String? {
        try {
            engine.stop()
        } catch (_: Throwable) {
        }
        val builder = Builder()
            .setSession(req.title)
            .setMtu(req.mtu)
            .addAddress(TUN_ADDRESS, 30)
            .addRoute("0.0.0.0", 0)
            .addDnsServer("1.1.1.1")
            .addDnsServer("8.8.8.8")
        if (req.blockIpv6) {
            builder.addAddress("fd00:172:19::1", 126)
            builder.addRoute("::", 0)
        }
        if (Build.VERSION.SDK_INT >= 29) builder.setMetered(false)
        applySplit(builder, req)
        val fd = builder.establish() ?: return "VPN permission was revoked"
        synchronized(lock) {
            val old = tun
            tun = fd
            try {
                old?.close()
            } catch (_: Exception) {
            }
        }
        if (gen != generation || userStopped) {
            closeTun()
            return "Cancelled"
        }
        try {
            engine.start(this, req, fd) { reason -> onEngineStopped(gen, reason) }
        } catch (e: Throwable) {
            return e.message ?: e.javaClass.simpleName
        }
        if (req.wakelock) acquireWakeLock()
        startStats()
        VpnBridge.emit(mapOf("ip" to TUN_ADDRESS))
        VpnBridge.emitState("connected", "Tunnel up via ${req.serverHost}")
        updateNotification(req.title, "Connected")
        return null
    }

    private fun applySplit(b: Builder, req: VpnRequest) {
        if (req.splitApps.isEmpty()) return
        for (pkg in req.splitApps) {
            try {
                when (req.splitMode) {
                    "exclude" -> b.addDisallowedApplication(pkg)
                    "include" -> b.addAllowedApplication(pkg)
                }
            } catch (_: PackageManager.NameNotFoundException) {
            }
        }
    }

    private fun onEngineStopped(gen: Int, reason: String?) {
        if (gen != generation || userStopped) return
        val req = request ?: return
        stopStats()
        releaseWakeLock()
        val why = reason ?: "Connection lost"
        if (req.retry) {
            val g = ++generation
            VpnBridge.emitState(
                "connecting",
                if (req.killSwitch) "$why - kill switch is blocking traffic" else why
            )
            if (!req.killSwitch) closeTun()
            worker.execute { connectLoop(req, g) }
        } else if (req.killSwitch) {
            VpnBridge.emitState(
                "error",
                "$why - kill switch is blocking traffic. Use Disconnect in the notification to restore internet."
            )
        } else {
            fail(why)
        }
    }

    private fun fail(message: String) {
        stopStats()
        try {
            engine.stop()
        } catch (_: Throwable) {
        }
        closeTun()
        releaseWakeLock()
        running = false
        VpnBridge.emitState("error", message)
        stopForegroundCompat()
        stopSelf()
    }

    private fun teardown() {
        VpnBridge.emitState("disconnecting", "Disconnecting")
        stopStats()
        try {
            engine.stop()
        } catch (_: Throwable) {
        }
        closeTun()
        releaseWakeLock()
        running = false
        VpnBridge.emitState("disconnected", "Disconnected")
        stopForegroundCompat()
        stopSelf()
    }

    private fun closeTun() {
        synchronized(lock) {
            try {
                tun?.close()
            } catch (_: Exception) {
            }
            tun = null
        }
    }

    private fun acquireWakeLock() {
        releaseWakeLock()
        val pm = getSystemService(POWER_SERVICE) as PowerManager
        wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "janan:vpn").apply {
            setReferenceCounted(false)
            acquire()
        }
    }

    private fun releaseWakeLock() {
        try {
            wakeLock?.let { if (it.isHeld) it.release() }
        } catch (_: Exception) {
        }
        wakeLock = null
    }

    private fun startStats() {
        stopStats()
        baseDown = TrafficStats.getUidRxBytes(Process.myUid()).coerceAtLeast(0)
        baseUp = TrafficStats.getUidTxBytes(Process.myUid()).coerceAtLeast(0)
        lastDown = 0
        lastUp = 0
        tick = 0
        statsTask = scheduler.scheduleAtFixedRate(Runnable {
            val totals = engine.totals()
            val down: Long
            val up: Long
            if (totals != null) {
                down = totals[0]
                up = totals[1]
            } else {
                down = (TrafficStats.getUidRxBytes(Process.myUid()) - baseDown).coerceAtLeast(0)
                up = (TrafficStats.getUidTxBytes(Process.myUid()) - baseUp).coerceAtLeast(0)
            }
            val downSpeed = (down - lastDown).coerceAtLeast(0)
            val upSpeed = (up - lastUp).coerceAtLeast(0)
            lastDown = down
            lastUp = up
            VpnBridge.emit(
                mapOf("down" to downSpeed, "up" to upSpeed, "totalDown" to down, "totalUp" to up)
            )
            tick++
            if (tick % 2 == 0) {
                request?.let { updateNotification(it.title, "Down ${fmtSpeed(downSpeed)}   Up ${fmtSpeed(upSpeed)}") }
            }
        }, 1, 1, TimeUnit.SECONDS)
    }

    private fun stopStats() {
        statsTask?.cancel(false)
        statsTask = null
    }

    private fun fmtSpeed(bytesPerSecond: Long): String =
        if (bytesPerSecond >= 1048576) {
            String.format(Locale.US, "%.1f MB/s", bytesPerSecond / 1048576.0)
        } else {
            String.format(Locale.US, "%.0f KB/s", bytesPerSecond / 1024.0)
        }

    private fun showForeground(title: String, text: String) {
        val n = buildNotification(title, text)
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(NOTIFICATION_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(NOTIFICATION_ID, n)
        }
    }

    private fun updateNotification(title: String, text: String) {
        val nm = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
        nm.notify(NOTIFICATION_ID, buildNotification(title, text))
    }

    @Suppress("DEPRECATION")
    private fun buildNotification(title: String, text: String): Notification {
        val open = packageManager.getLaunchIntentForPackage(packageName) ?: Intent()
        val flags = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        val openPi = PendingIntent.getActivity(this, 0, open, flags)
        val stopIntent = Intent(this, JananVpnService::class.java).setAction(ACTION_STOP)
        val stopPi = PendingIntent.getService(this, 1, stopIntent, flags)
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            Notification.Builder(this)
        }
        return builder
            .setContentTitle(title)
            .setContentText(text)
            .setSmallIcon(android.R.drawable.ic_lock_lock)
            .setContentIntent(openPi)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .addAction(
                Notification.Action.Builder(android.R.drawable.ic_menu_close_clear_cancel, "Disconnect", stopPi).build()
            )
            .build()
    }

    @Suppress("DEPRECATION")
    private fun stopForegroundCompat() {
        if (Build.VERSION.SDK_INT >= 24) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            stopForeground(true)
        }
    }

    override fun onRevoke() {
        userStopped = true
        generation++
        Thread { teardown() }.start()
    }

    override fun onDestroy() {
        userStopped = true
        stopStats()
        try {
            engine.stop()
        } catch (_: Throwable) {
        }
        closeTun()
        releaseWakeLock()
        running = false
        worker.shutdownNow()
        scheduler.shutdownNow()
        super.onDestroy()
    }
}
