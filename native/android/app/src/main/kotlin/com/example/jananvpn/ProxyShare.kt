package com.example.jananvpn

import java.io.InputStream
import java.io.OutputStream
import java.net.InetSocketAddress
import java.net.ServerSocket
import java.net.Socket
import java.net.URI
import java.util.concurrent.Executors

class ProxyShare(private val port: Int) {
    private var server: ServerSocket? = null
    private val pool = Executors.newCachedThreadPool()

    @Volatile
    private var active = false

    fun start() {
        val s = ServerSocket()
        s.reuseAddress = true
        s.bind(InetSocketAddress(port))
        server = s
        active = true
        pool.execute { acceptLoop(s) }
    }

    fun stop() {
        active = false
        try {
            server?.close()
        } catch (_: Exception) {
        }
        pool.shutdownNow()
    }

    private fun acceptLoop(s: ServerSocket) {
        while (active) {
            val client = try {
                s.accept()
            } catch (_: Exception) {
                break
            }
            pool.execute { handle(client) }
        }
    }

    private fun readHead(input: InputStream): String? {
        val sb = StringBuilder()
        while (sb.length < 16384) {
            val c = input.read()
            if (c < 0) return null
            sb.append(c.toChar())
            if (sb.length >= 4 && sb.endsWith("\r\n\r\n")) return sb.substring(0, sb.length - 4)
        }
        return null
    }

    private fun open(host: String, port: Int): Socket {
        val s = Socket()
        s.connect(InetSocketAddress(host, port), 15000)
        return s
    }

    private fun handle(client: Socket) {
        var remote: Socket? = null
        try {
            client.soTimeout = 30000
            val input = client.getInputStream()
            val head = readHead(input) ?: return
            val lines = head.split("\r\n")
            val parts = lines[0].split(" ")
            if (parts.size < 3) return
            val method = parts[0]
            val target = parts[1]
            if (method.equals("CONNECT", ignoreCase = true)) {
                val idx = target.lastIndexOf(':')
                val host = if (idx > 0) target.substring(0, idx) else target
                val p = if (idx > 0) target.substring(idx + 1).toIntOrNull() ?: 443 else 443
                remote = open(host, p)
                val out = client.getOutputStream()
                out.write("HTTP/1.1 200 Connection Established\r\n\r\n".toByteArray())
                out.flush()
            } else {
                val uri = URI(target)
                val host = uri.host ?: return
                val p = if (uri.port > 0) uri.port else 80
                remote = open(host, p)
                val path = (uri.rawPath ?: "").ifEmpty { "/" } + (uri.rawQuery?.let { "?$it" } ?: "")
                val sb = StringBuilder()
                sb.append(method).append(' ').append(path).append(' ').append(parts[2]).append("\r\n")
                for (i in 1 until lines.size) {
                    val l = lines[i]
                    if (l.isEmpty() || l.startsWith("Proxy-", ignoreCase = true)) continue
                    sb.append(l).append("\r\n")
                }
                sb.append("Connection: close\r\n\r\n")
                val ro = remote.getOutputStream()
                ro.write(sb.toString().toByteArray())
                ro.flush()
            }
            client.soTimeout = 0
            val r = remote
            pool.execute { pipe(r.getInputStream(), client.getOutputStream(), r, client) }
            pipe(input, r.getOutputStream(), client, r)
        } catch (_: Exception) {
        } finally {
            try {
                remote?.close()
            } catch (_: Exception) {
            }
            try {
                client.close()
            } catch (_: Exception) {
            }
        }
    }

    private fun pipe(src: InputStream, dst: OutputStream, a: Socket, b: Socket) {
        val buf = ByteArray(16384)
        try {
            while (true) {
                val n = src.read(buf)
                if (n < 0) break
                dst.write(buf, 0, n)
                dst.flush()
            }
        } catch (_: Exception) {
        } finally {
            try {
                a.close()
            } catch (_: Exception) {
            }
            try {
                b.close()
            } catch (_: Exception) {
            }
        }
    }
}
