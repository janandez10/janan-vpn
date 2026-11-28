package com.example.jananvpn

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.VpnService
import android.os.ParcelFileDescriptor
import android.system.OsConstants
import java.io.File
import java.io.RandomAccessFile
import java.lang.reflect.InvocationHandler
import java.lang.reflect.InvocationTargetException
import java.lang.reflect.Method
import java.lang.reflect.Proxy
import java.net.Inet4Address
import java.net.Inet6Address
import java.net.InetAddress
import java.net.NetworkInterface

class LibboxEngine : CoreEngine {
    companion object {
        private const val PKG = "io.nekohasekai.libbox."
        private val setupLock = Any()

        @Volatile
        private var setupDone = false
    }

    private var vpn: VpnService? = null
    private var tun: ParcelFileDescriptor? = null
    private var server: Any? = null
    private var callback: ConnectivityManager.NetworkCallback? = null
    private var tailThread: Thread? = null

    @Volatile
    private var tailing = false

    override val available: Boolean
        get() = try {
            Class.forName(PKG + "Libbox")
            true
        } catch (_: Throwable) {
            false
        }

    override fun start(vpn: VpnService, request: VpnRequest, tun: ParcelFileDescriptor, onStopped: (String?) -> Unit) {
        if (request.serverHost == "your.server.com") {
            throw IllegalStateException("Import a real server link first. The default server is only a placeholder.")
        }
        this.vpn = vpn
        this.tun = tun
        val libbox = Class.forName(PKG + "Libbox")
        val workDir = ensureSetup(vpn, libbox)
        CrashLog.markEngineStarting(vpn)
        val logFile = File(workDir, "box.log")
        logFile.delete()
        val platform = proxy(Class.forName(PKG + "PlatformInterface")) { name, args, method ->
            platformCall(name, args, method)
        }
        val handler = proxy(Class.forName(PKG + "CommandServerHandler")) { _, _, method ->
            defaultFor(method)
        }
        val serverClass = Class.forName(PKG + "CommandServer")
        val ctor = serverClass.constructors.first { it.parameterTypes.size == 2 }
        val created: Any = try {
            ctor.newInstance(handler, platform)
        } catch (e: InvocationTargetException) {
            throw e.targetException ?: e
        }
        server = created
        callMethod(created, "start")
        val overrideOptions = Class.forName(PKG + "OverrideOptions").getDeclaredConstructor().newInstance()
        try {
            callMethod(created, "startOrReloadService", SingBoxConfig.build(request, logFile.path), overrideOptions)
        } catch (e: Throwable) {
            if (e.message?.contains("gvisor", ignoreCase = true) == true) {
                callMethod(
                    created,
                    "startOrReloadService",
                    SingBoxConfig.build(request, logFile.path, "system"),
                    overrideOptions
                )
            } else {
                throw e
            }
        }
        startTail(logFile)
    }

    override fun stop() {
        tailing = false
        tailThread?.interrupt()
        tailThread = null
        stopMonitor()
        vpn?.let { CrashLog.markEngineStopped(it) }
        val s = server ?: return
        server = null
        try {
            callMethod(s, "closeService")
        } catch (_: Throwable) {
        }
        try {
            callMethod(s, "close")
        } catch (_: Throwable) {
        }
    }

    override fun totals(): LongArray? = null

    private fun ensureSetup(ctx: Context, libbox: Class<*>): File {
        val base = File(ctx.filesDir, "libbox")
        val work = File(base, "work")
        val temp = File(ctx.cacheDir, "libbox")
        base.mkdirs()
        work.mkdirs()
        temp.mkdirs()
        if (setupDone) return work
        synchronized(setupLock) {
            if (setupDone) return work
            val optionsClass = Class.forName(PKG + "SetupOptions")
            val options = optionsClass.getDeclaredConstructor().newInstance()
            put(options, "setBasePath", base.path)
            put(options, "setWorkingPath", work.path)
            put(options, "setTempPath", temp.path)
            put(options, "setFixAndroidStack", true)
            put(options, "setLogMaxLines", 1000)
            put(options, "setDebug", false)
            val setup = libbox.methods.firstOrNull {
                it.name == "setup" && it.parameterTypes.size == 1 && it.parameterTypes[0] == optionsClass
            } ?: throw IllegalStateException("This libbox version is not supported (no setup with SetupOptions)")
            try {
                setup.invoke(null, options)
            } catch (e: InvocationTargetException) {
                throw e.targetException ?: e
            }
            try {
                libbox.getMethod("redirectStderr", String::class.java)
                    .invoke(null, CrashLog.goCrashFile(ctx).path)
            } catch (_: Throwable) {
            }
            setupDone = true
        }
        return work
    }

    private fun platformCall(name: String, args: Array<out Any?>, method: Method): Any? {
        return when (name.lowercase()) {
            "localdnstransport" -> null
            "useplatformautodetectinterfacecontrol" -> true
            "autodetectinterfacecontrol" -> {
                val fd = (args[0] as Number).toInt()
                val ok = vpn?.protect(fd) ?: false
                if (!ok) throw IllegalStateException("protect(fd) failed")
                null
            }
            "opentun" -> tun?.fd ?: throw IllegalStateException("tun is not ready")
            "useprocfs" -> false
            "findconnectionowner", "packagenamebyuid", "uidbypackagename" ->
                throw UnsupportedOperationException("not supported")
            "useplatformdefaultinterfacemonitor", "useplatforminterfacegetter" -> true
            "startdefaultinterfacemonitor" -> {
                startMonitor(args[0])
                null
            }
            "closedefaultinterfacemonitor" -> {
                stopMonitor()
                null
            }
            "getinterfaces" -> buildInterfaces()
            "undernetworkextension", "includeallnetworks" -> false
            "readwifistate" -> null
            "cleardnscache", "sendnotification" -> null
            "writelog" -> {
                log(args.firstOrNull()?.toString())
                null
            }
            else -> defaultFor(method)
        }
    }

    private fun log(message: String?) {
        if (!message.isNullOrEmpty()) VpnBridge.emit(mapOf("message" to message.take(220)))
    }

    private fun startMonitor(listener: Any?) {
        stopMonitor()
        val ctx = vpn ?: return
        if (listener == null) return
        val cm = ctx.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        val listenerClass = Class.forName(PKG + "InterfaceUpdateListener")
        val update = listenerClass.methods.firstOrNull {
            it.name.equals("updateDefaultInterface", ignoreCase = true)
        } ?: return
        val push: (Network?) -> Unit = { network ->
            var name = ""
            var index = -1
            var expensive = false
            try {
                if (network != null) {
                    name = cm.getLinkProperties(network)?.interfaceName ?: ""
                    if (name.isNotEmpty()) index = NetworkInterface.getByName(name)?.index ?: -1
                    val caps = cm.getNetworkCapabilities(network)
                    expensive = caps != null && !caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED)
                }
                var firstBoolean = true
                val params = update.parameterTypes
                val values = arrayOfNulls<Any>(params.size)
                for (i in params.indices) {
                    val p = params[i]
                    if (p == String::class.java) {
                        values[i] = name
                    } else if (p == Int::class.javaPrimitiveType) {
                        values[i] = index
                    } else if (p == Boolean::class.javaPrimitiveType) {
                        values[i] = if (firstBoolean) expensive else false
                        firstBoolean = false
                    }
                }
                update.invoke(listener, *values)
            } catch (_: Throwable) {
            }
        }
        val cb = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                push(network)
            }

            override fun onCapabilitiesChanged(network: Network, networkCapabilities: NetworkCapabilities) {
                push(network)
            }

            override fun onLost(network: Network) {
                push(null)
            }
        }
        callback = cb
        val request = NetworkRequest.Builder()
            .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .build()
        cm.requestNetwork(request, cb)
    }

    private fun stopMonitor() {
        val cb = callback ?: return
        callback = null
        try {
            val cm = vpn?.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            cm?.unregisterNetworkCallback(cb)
        } catch (_: Throwable) {
        }
    }

    @Suppress("DEPRECATION")
    private fun buildInterfaces(): Any {
        val ctx = vpn ?: throw IllegalStateException("service is not ready")
        val cm = ctx.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        val local = NetworkInterface.getNetworkInterfaces()?.toList() ?: emptyList()
        val boxClass = Class.forName(PKG + "NetworkInterface")
        val stringIterator = Class.forName(PKG + "StringIterator")
        val items = ArrayList<Any?>()
        for (network in cm.allNetworks) {
            try {
                val link = cm.getLinkProperties(network) ?: continue
                val caps = cm.getNetworkCapabilities(network) ?: continue
                val name = link.interfaceName ?: continue
                val iface = local.firstOrNull { it.name == name } ?: continue
                val box = boxClass.getDeclaredConstructor().newInstance()
                put(box, "setName", name)
                put(box, "setIndex", iface.index)
                put(box, "setMTU", iface.mtu)
                val dnsServers = link.dnsServers.mapNotNull { it.hostAddress?.substringBefore('%')?.ifEmpty { null } }
                put(box, "setDNSServer", iterator(stringIterator, dnsServers))
                put(box, "setType", interfaceType(caps))
                // sing-box parses each address with netip.MustParsePrefix, which kills the whole
                // app on a single malformed entry, so only pass prefixes that are guaranteed valid.
                val addresses = link.linkAddresses.mapNotNull { safePrefix(it.address, it.prefixLength) }.distinct()
                put(box, "setAddresses", iterator(stringIterator, addresses))
                put(box, "setFlags", flagsOf(iface))
                put(box, "setMetered", !caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED))
                items.add(box)
            } catch (_: Throwable) {
            }
        }
        return iterator(Class.forName(PKG + "NetworkInterfaceIterator"), items)
    }

    private fun safePrefix(address: InetAddress?, length: Int): String? {
        if (address == null) return null
        val clean = try {
            InetAddress.getByAddress(address.address)
        } catch (_: Throwable) {
            return null
        }
        val max = when (clean) {
            is Inet4Address -> 32
            is Inet6Address -> 128
            else -> return null
        }
        if (length < 0 || length > max) return null
        val host = clean.hostAddress?.substringBefore('%')
        if (host.isNullOrEmpty()) return null
        return "$host/$length"
    }

    private fun interfaceType(caps: NetworkCapabilities): Int = when {
        caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> constant("InterfaceTypeWIFI", 0)
        caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> constant("InterfaceTypeCellular", 1)
        caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> constant("InterfaceTypeEthernet", 2)
        else -> constant("InterfaceTypeOther", 3)
    }

    private fun constant(name: String, fallback: Int): Int = try {
        Class.forName(PKG + "Libbox").getField(name).getInt(null)
    } catch (_: Throwable) {
        fallback
    }

    private fun flagsOf(n: NetworkInterface): Int {
        var f = 0
        if (n.isUp) f = OsConstants.IFF_UP or OsConstants.IFF_RUNNING
        if (n.isLoopback) f = f or OsConstants.IFF_LOOPBACK
        if (n.isPointToPoint) f = f or OsConstants.IFF_POINTOPOINT
        if (n.supportsMulticast()) f = f or OsConstants.IFF_MULTICAST
        return f
    }

    private fun startTail(file: File) {
        tailing = true
        val t = Thread {
            var offset = 0L
            while (tailing) {
                try {
                    if (file.exists() && file.length() < offset) offset = 0L
                    if (file.exists() && file.length() > offset) {
                        RandomAccessFile(file, "r").use { raf ->
                            raf.seek(offset)
                            var line = raf.readLine()
                            while (line != null) {
                                VpnBridge.emit(mapOf("message" to line.take(220)))
                                line = raf.readLine()
                            }
                            offset = raf.filePointer
                        }
                    }
                    Thread.sleep(1500)
                } catch (_: InterruptedException) {
                    return@Thread
                } catch (_: Throwable) {
                }
            }
        }
        t.isDaemon = true
        t.start()
        tailThread = t
    }

    private fun proxy(iface: Class<*>, handler: (String, Array<out Any?>, Method) -> Any?): Any {
        return Proxy.newProxyInstance(iface.classLoader, arrayOf(iface), InvocationHandler { self, method, args ->
            val a: Array<out Any?> = args ?: emptyArray<Any?>()
            when (method.name) {
                "toString" -> "Libbox" + iface.simpleName
                "hashCode" -> System.identityHashCode(self)
                "equals" -> self === a.firstOrNull()
                else -> handler(method.name, a, method)
            }
        })
    }

    private fun iterator(iface: Class<*>, items: List<Any?>): Any {
        val position = intArrayOf(0)
        return proxy(iface) { name, _, method ->
            when (name.lowercase()) {
                "hasnext" -> position[0] < items.size
                "next" -> items[position[0]++]
                "len" -> if (method.returnType == Long::class.javaPrimitiveType) items.size.toLong() else items.size
                else -> defaultFor(method)
            }
        }
    }

    private fun defaultFor(method: Method): Any? {
        val t = method.returnType
        return when {
            t == Void.TYPE -> null
            t == Boolean::class.javaPrimitiveType -> false
            t == Int::class.javaPrimitiveType -> 0
            t == Long::class.javaPrimitiveType -> 0L
            t == Short::class.javaPrimitiveType -> 0.toShort()
            t == Byte::class.javaPrimitiveType -> 0.toByte()
            t == Float::class.javaPrimitiveType -> 0f
            t == Double::class.javaPrimitiveType -> 0.0
            t == String::class.java -> ""
            t.isInterface && t.simpleName.endsWith("Iterator") -> iterator(t, emptyList())
            else -> null
        }
    }

    private fun put(target: Any, name: String, value: Any?) {
        val m = target.javaClass.methods.firstOrNull {
            it.name.equals(name, ignoreCase = true) && it.parameterTypes.size == 1
        } ?: return
        val t = m.parameterTypes[0]
        val v: Any? = when {
            value is Number && (t == Long::class.javaPrimitiveType || t == Long::class.javaObjectType) -> value.toLong()
            value is Number && (t == Int::class.javaPrimitiveType || t == Int::class.javaObjectType) -> value.toInt()
            else -> value
        }
        try {
            m.invoke(target, v)
        } catch (_: Throwable) {
        }
    }

    private fun callMethod(target: Any, name: String, vararg args: Any?): Any? {
        val method = target.javaClass.methods.firstOrNull { m ->
            m.name.equals(name, ignoreCase = true) && m.parameterTypes.size == args.size && fits(m.parameterTypes, args)
        } ?: throw NoSuchMethodException(target.javaClass.simpleName + "." + name)
        try {
            return method.invoke(target, *args)
        } catch (e: InvocationTargetException) {
            throw e.targetException ?: e
        }
    }

    private fun fits(types: Array<Class<*>>, args: Array<out Any?>): Boolean {
        for (i in types.indices) {
            val a = args[i] ?: continue
            if (!boxed(types[i]).isInstance(a)) return false
        }
        return true
    }

    private fun boxed(t: Class<*>): Class<*> {
        if (!t.isPrimitive) return t
        return when (t) {
            Boolean::class.javaPrimitiveType -> Boolean::class.javaObjectType
            Int::class.javaPrimitiveType -> Int::class.javaObjectType
            Long::class.javaPrimitiveType -> Long::class.javaObjectType
            Short::class.javaPrimitiveType -> Short::class.javaObjectType
            Byte::class.javaPrimitiveType -> Byte::class.javaObjectType
            Float::class.javaPrimitiveType -> Float::class.javaObjectType
            Double::class.javaPrimitiveType -> Double::class.javaObjectType
            else -> t
        }
    }
}
