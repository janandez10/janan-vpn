
package com.example.jananvpn

import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.EventChannel

object VpnBridge {
    private val main = Handler(Looper.getMainLooper())

    @Volatile
    private var sink: EventChannel.EventSink? = null

    @Volatile
    var state: String = "disconnected"
        private set

    @Volatile
    private var lastMessage: String = ""

    fun attach(s: EventChannel.EventSink?) {
        sink = s
        emit(mapOf("state" to state, "message" to lastMessage))
    }

    fun detach() {
        sink = null
    }

    fun emit(event: Map<String, Any?>) {
        main.post { sink?.success(event) }
    }

    fun emitState(newState: String, message: String? = null) {
        state = newState
        val e = HashMap<String, Any?>()
        e["state"] = newState
        if (message != null) {
            lastMessage = message
            e["message"] = message
        }
        emit(e)
    }
}
