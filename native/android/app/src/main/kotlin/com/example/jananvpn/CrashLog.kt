
package com.example.jananvpn

import android.content.Context
import java.io.File
import java.io.PrintWriter
import java.io.StringWriter

/**
 * Records crashes so they can be shown in Connection Logs the next time the app opens.
 * - Kotlin/Java crashes: caught by an uncaught-exception handler.
 * - sing-box (Go) crashes: libbox writes them to go_crash.log via redirectStderr.
 * - Anything else: a marker file left behind while the engine was running.
 */
object CrashLog {
    @Volatile
    private var installed = false

    private fun dir(ctx: Context): File = File(ctx.filesDir, "crash").apply { mkdirs() }

    fun goCrashFile(ctx: Context): File = File(dir(ctx), "go_crash.log")

    private fun javaCrashFile(ctx: Context): File = File(dir(ctx), "java_crash.log")

    private fun markerFile(ctx: Context): File = File(dir(ctx), "engine_running")

    fun install(ctx: Context) {
        if (installed) return
        installed = true
        val app = ctx.applicationContext
        val previous = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { thread, error ->
            try {
                val sw = StringWriter()
                error.printStackTrace(PrintWriter(sw))
                javaCrashFile(app).writeText("Thread: ${thread.name}\n$sw")
            } catch (_: Throwable) {
            }
            previous?.uncaughtException(thread, error)
        }
    }

    fun markEngineStarting(ctx: Context) {
        try {
            markerFile(ctx).writeText(System.currentTimeMillis().toString())
        } catch (_: Throwable) {
        }
    }

    fun markEngineStopped(ctx: Context) {
        try {
            markerFile(ctx).delete()
        } catch (_: Throwable) {
        }
    }

    /**
     * Reads and clears whatever the previous run left behind.
     * Returns the lines to show in Connection Logs, or an empty list if the last run was clean.
     */
    @Synchronized
    fun collect(ctx: Context): List<String> {
        val out = ArrayList<String>()
        try {
            val goFiles = listOf(goCrashFile(ctx), File(goCrashFile(ctx).path + ".old"))
            for (f in goFiles) {
                if (f.exists() && f.length() > 0) {
                    out.add("=== sing-box core crashed last time ===")
                    out.addAll(f.readLines().map { it.trim() }.filter { it.isNotEmpty() }.take(60))
                }
                f.delete()
            }
            val java = javaCrashFile(ctx)
            if (java.exists() && java.length() > 0) {
                out.add("=== App crashed last time ===")
                out.addAll(java.readLines().map { it.trim() }.filter { it.isNotEmpty() }.take(30))
            }
            java.delete()
            val marker = markerFile(ctx)
            if (marker.exists()) {
                if (out.isEmpty()) {
                    out.add("=== The app closed unexpectedly while the VPN engine was running last time ===")
                    out.add("No error text was captured (native crash, phone restart, or force stop).")
                }
                marker.delete()
            }
        } catch (_: Throwable) {
        }
        return out
    }
}
