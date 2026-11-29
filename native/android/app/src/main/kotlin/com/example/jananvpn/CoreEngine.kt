package com.example.jananvpn

import android.net.VpnService
import android.os.ParcelFileDescriptor
import org.json.JSONObject

data class VpnRequest(
    val title: String,
    val serverHost: String,
    val outbound: String,
    val mtu: Int,
    val dnsProtocol: String,
    val dnsIp: String,
    val dnsDohUrl: String,
    val dnsDotHost: String,
    val forwardDns: Boolean,
    val adBlock: Boolean,
    val adBlockDomains: List<String>,
    val splitDnsDomains: List<String>,
    val forwardUdp: Boolean,
    val compression: Boolean,
    val wakelock: Boolean,
    val retry: Boolean,
    val killSwitch: Boolean,
    val blockIpv6: Boolean,
    val fragment: Boolean,
    val splitMode: String,
    val splitApps: List<String>
) {
    companion object {
        fun fromJson(json: String): VpnRequest {
            val o = JSONObject(json)
            val dns = o.optJSONObject("dns")
            val apps = o.optJSONArray("splitApps")
            val list = ArrayList<String>()
            if (apps != null) {
                for (i in 0 until apps.length()) list.add(apps.getString(i))
            }
            fun strings(key: String): List<String> {
                val arr = dns?.optJSONArray(key) ?: return emptyList()
                return (0 until arr.length()).map { arr.getString(it) }
            }
            return VpnRequest(
                title = o.optString("title", "Janan VPN"),
                serverHost = o.optString("serverHost"),
                outbound = o.optJSONObject("outbound")?.toString() ?: "{}",
                mtu = o.optInt("mtu", 1400),
                dnsProtocol = dns?.optString("protocol", "doh") ?: "doh",
                dnsIp = dns?.optString("ip", "1.1.1.1") ?: "1.1.1.1",
                dnsDohUrl = dns?.optString("dohUrl", "https://1.1.1.1/dns-query") ?: "https://1.1.1.1/dns-query",
                dnsDotHost = dns?.optString("dotHost", "cloudflare-dns.com") ?: "cloudflare-dns.com",
                forwardDns = dns?.optBoolean("forward", false) ?: false,
                adBlock = dns?.optBoolean("adBlock", false) ?: false,
                adBlockDomains = strings("adBlockDomains"),
                splitDnsDomains = strings("splitDomains"),
                forwardUdp = o.optBoolean("forwardUdp", false),
                compression = o.optBoolean("compression", false),
                wakelock = o.optBoolean("wakelock", true),
                retry = o.optBoolean("retry", false),
                killSwitch = o.optBoolean("killSwitch", false),
                blockIpv6 = o.optBoolean("blockIpv6", true),
                fragment = o.optBoolean("fragment", false),
                splitMode = o.optString("splitMode", "off"),
                splitApps = list
            )
        }
    }
}

interface CoreEngine {
    val available: Boolean
    val unavailableReason: String? get() = null
    fun start(vpn: VpnService, request: VpnRequest, tun: ParcelFileDescriptor, onStopped: (String?) -> Unit)
    fun stop()
    fun totals(): LongArray?
}

class NoCoreEngine : CoreEngine {
    override val available: Boolean = false

    override fun start(vpn: VpnService, request: VpnRequest, tun: ParcelFileDescriptor, onStopped: (String?) -> Unit) {
        throw IllegalStateException("Core engine is not installed in this build yet")
    }

    override fun stop() {}

    override fun totals(): LongArray? = null
}

object EngineFactory {
    fun create(): CoreEngine = LibboxEngine()
}
