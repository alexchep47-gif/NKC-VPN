package com.nkcvpn.nkc_vpn

import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID

/** Builds the JSON documents handed to libXray. Pure: no Android dependency. */
internal object XrayConfig {
    const val PROXY_TAG = "nkc-proxy"
    private const val TUN_TAG = "nkc-tun-in"
    private const val DNS_TAG = "nkc-dns-out"
    private const val BLOCK_TAG = "nkc-block"

    /** The phone's DNS server: an address inside the tunnel that only Xray answers. */
    const val TUN_DNS = "10.255.0.2"
    const val MTU = 1420

    /** Only the outbound: enough for libXray to test the account before the VPN opens. */
    fun probe(profile: JSONObject, serverAddress: String): String =
        JSONObject()
            .put("outbounds", JSONArray().put(outbound(profile, serverAddress)))
            .toString()

    /**
     * Full tunnel configuration.
     *
     * The TUN descriptor must travel in the root `env` object. Go never sees
     * variables set with android.system.Os.setenv: Xray would then fall back to
     * descriptor 0 and "run" without reading a single packet of the phone.
     */
    fun tunnel(profile: JSONObject, serverAddress: String, tunFd: Int, verbose: Boolean = false): String {
        require(tunFd > 0) { "Descripteur TUN invalide" }
        return JSONObject()
            .put("env", JSONObject().put("xray.tun.fd", tunFd.toString()))
            // Debug builds only: Xray's info log names hosts, never the account.
            .put("log", JSONObject().put("loglevel", if (verbose) "info" else "warning"))
            .put(
                "inbounds",
                JSONArray().put(
                    JSONObject()
                        .put("tag", TUN_TAG)
                        .put("protocol", "tun")
                        // Without a name Xray lists the network interfaces to find a free
                        // one, which Android forbids: the configuration is then refused.
                        .put("settings", JSONObject().put("name", "tun0").put("mtu", MTU))
                )
            )
            // The phone's DNS questions (port 53) are answered by Xray itself, which asks
            // over DNS-over-HTTPS through the server: one lasting connection instead of
            // one per question, which public resolvers end up throttling.
            .put(
                "dns",
                JSONObject()
                    .put("servers", JSONArray().put("https://1.1.1.1/dns-query").put("https://8.8.8.8/dns-query"))
                    // The tunnel routes IPv4 only: an IPv6 answer would lead nowhere.
                    .put("queryStrategy", "UseIPv4")
            )
            .put(
                "routing",
                JSONObject().put(
                    "rules",
                    JSONArray()
                        .put(
                            JSONObject()
                                .put("inboundTag", JSONArray().put(TUN_TAG))
                                .put("port", "53")
                                .put("outboundTag", DNS_TAG)
                        )
                        // Android first tries DNS over TLS (port 853) on the DNS server. Refused
                        // at once, it falls back to port 53 instead of waiting for minutes.
                        .put(
                            JSONObject()
                                .put("inboundTag", JSONArray().put(TUN_TAG))
                                .put("ip", JSONArray().put(TUN_DNS))
                                .put("outboundTag", BLOCK_TAG)
                        )
                )
            )
            // The first outbound is the default: everything else goes to the server,
            // and so do Xray's own DNS queries.
            .put(
                "outbounds",
                JSONArray()
                    .put(outbound(profile, serverAddress))
                    .put(JSONObject().put("tag", DNS_TAG).put("protocol", "dns"))
                    .put(JSONObject().put("tag", BLOCK_TAG).put("protocol", "blackhole"))
            )
            .toString()
    }

    private fun outbound(profile: JSONObject, serverAddress: String): JSONObject {
        val port = profile.optInt("serverPort", 0)
        val uuid = profile.optString("uuid").trim()
        val serverName = profile.optString("serverName").trim()
        val flow = profile.optString("flow").trim()
        val webSocket = profile.optString("transport").trim() == "ws"
        require(serverAddress.isNotEmpty()) { "Adresse du serveur absente" }
        require(port in 1..65535) { "Port du serveur invalide" }
        require(runCatching { UUID.fromString(uuid) }.isSuccess) { "Identifiant de compte invalide" }

        val user = JSONObject().put("id", uuid).put("encryption", "none")
        // Vision only exists on raw TCP: a WebSocket account never carries it.
        if (flow.isNotEmpty() && !webSocket) user.put("flow", flow)

        return JSONObject()
            .put("tag", PROXY_TAG)
            .put("protocol", "vless")
            .put(
                "settings",
                JSONObject().put(
                    "vnext",
                    JSONArray().put(
                        JSONObject()
                            .put("address", serverAddress)
                            .put("port", port)
                            .put("users", JSONArray().put(user))
                    )
                )
            )
            .put("streamSettings", if (webSocket) webSocketStream(profile, serverName) else realityStream(profile, serverName))
    }

    private fun realityStream(profile: JSONObject, serverName: String): JSONObject {
        val publicKey = profile.optString("publicKey").trim()
        require(serverName.isNotEmpty() && publicKey.isNotEmpty()) { "Profil Reality incomplet" }
        return JSONObject()
            .put("network", "raw")
            .put("security", "reality")
            .put(
                "realitySettings",
                JSONObject()
                    .put("fingerprint", profile.optString("fingerprint").trim().ifEmpty { "chrome" })
                    .put("serverName", serverName)
                    .put("publicKey", publicKey)
                    .put("shortId", profile.optString("shortId").trim())
            )
    }

    /**
     * VLESS over WebSocket inside real TLS, as a web page would be fetched: the server's
     * certificate is checked against the phone's trusted authorities, never skipped.
     */
    private fun webSocketStream(profile: JSONObject, serverName: String): JSONObject {
        val path = profile.optString("path").trim()
        val host = profile.optString("host").trim().ifEmpty { serverName }
        require(serverName.isNotEmpty()) { "Nom TLS du serveur absent" }
        require(path.startsWith("/")) { "Chemin WebSocket invalide" }
        require(profile.optString("security").trim() == "tls") { "Le WebSocket doit passer par TLS" }
        return JSONObject()
            .put("network", "ws")
            .put("security", "tls")
            .put(
                "tlsSettings",
                JSONObject()
                    .put("serverName", serverName)
                    .put("fingerprint", profile.optString("fingerprint").trim().ifEmpty { "chrome" })
                    // nginx carries WebSocket over HTTP/1.1 only.
                    .put("alpn", JSONArray().put("http/1.1"))
            )
            .put("wsSettings", JSONObject().put("path", path).put("host", host))
    }
}
