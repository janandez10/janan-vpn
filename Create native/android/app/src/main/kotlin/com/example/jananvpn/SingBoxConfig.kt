package com.example.jananvpn

import org.json.JSONArray
import org.json.JSONObject
import java.net.URI

object SingBoxConfig {
    fun build(req: VpnRequest, logPath: String, stack: String = "gvisor"): String {
        val outbound = JSONObject(req.outbound)
        outbound.put("tag", "proxy")
        val tls = outbound.optJSONObject("tls")
        if (tls != null && req.fragment) tls.put("fragment", true)
        if (outbound.optString("type") == "vless" && !outbound.has("packet_encoding")) {
            outbound.put("packet_encoding", "xudp")
        }

        val servers = JSONArray()
        servers.put(remoteServer(req))
        servers.put(JSONObject().put("type", "udp").put("tag", "direct-dns").put("server", "8.8.8.8"))
        val dns = JSONObject()
            .put("servers", servers)
            .put("final", if (req.forwardDns) "remote" else "direct-dns")
        if (req.blockIpv6) dns.put("strategy", "ipv4_only")

        val rules = JSONArray()
            .put(JSONObject().put("action", "sniff"))
            .put(JSONObject().put("protocol", "dns").put("action", "hijack-dns"))
            .put(JSONObject().put("ip_is_private", true).put("outbound", "direct"))
        if (!req.forwardUdp) {
            rules.put(JSONObject().put("network", "udp").put("action", "reject"))
        }

        val route = JSONObject()
            .put("rules", rules)
            .put("final", "proxy")
            .put("auto_detect_interface", true)
            .put("default_domain_resolver", "direct-dns")

        val inbound = JSONObject()
            .put("type", "tun")
            .put("tag", "tun-in")
            .put("address", JSONArray().put("172.19.0.1/30"))
            .put("mtu", req.mtu)
            .put("auto_route", true)
            .put("stack", stack)

        val outbounds = JSONArray()
            .put(outbound)
            .put(JSONObject().put("type", "direct").put("tag", "direct"))

        val root = JSONObject()
            .put("log", JSONObject().put("level", "warn").put("timestamp", true).put("output", logPath))
            .put("dns", dns)
            .put("inbounds", JSONArray().put(inbound))
            .put("outbounds", outbounds)
            .put("route", route)
        return root.toString()
    }

    private fun remoteServer(req: VpnRequest): JSONObject {
        if (req.dohEnabled) {
            try {
                val uri = URI(req.dohUrl)
                val host = uri.host
                if (host != null) {
                    val path = if (uri.rawPath.isNullOrEmpty()) "/dns-query" else uri.rawPath
                    return JSONObject()
                        .put("type", "https")
                        .put("tag", "remote")
                        .put("server", host)
                        .put("server_port", if (uri.port > 0) uri.port else 443)
                        .put("path", path)
                        .put("detour", "proxy")
                }
            } catch (_: Exception) {
            }
        }
        return JSONObject()
            .put("type", "udp")
            .put("tag", "remote")
            .put("server", "1.1.1.1")
            .put("detour", "proxy")
    }
}
