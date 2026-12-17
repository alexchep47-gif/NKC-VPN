package com.nkcvpn.nkc_vpn

import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID

/** Builds the JSON documents handed to libXray. Pure: no Android dependency. */
internal object XrayConfig {
    const val PROXY_TAG = "nkc-proxy"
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
    fun tunnel(profile: JSONObject, serverAddress: String, tunFd: Int): String {
        require(tunFd > 0) { "Descripteur TUN invalide" }
        return JSONObject()
            .put("env", JSONObject().put("xray.tun.fd", tunFd.toString()))
            .put("log", JSONObject().put("loglevel", "warning"))
            .put(
                "inbounds",
                JSONArray().put(
                    JSONObject()
                        .put("tag", "nkc-tun-in")
                        .put("protocol", "tun")
                        // Without a name Xray lists the network interfaces to find a free
                        // one, which Android forbids: the configuration is then refused.
                        .put("settings", JSONObject().put("name", "tun0").put("mtu", MTU))
                )
            )
            // A single outbound: everything that enters the tunnel goes to the server.
            .put("outbounds", JSONArray().put(outbound(profile, serverAddress)))
            .toString()
    }

    private fun outbound(profile: JSONObject, serverAddress: String): JSONObject {
        val port = profile.optInt("serverPort", 0)
        val uuid = profile.optString("uuid").trim()
        val serverName = profile.optString("serverName").trim()
        val publicKey = profile.optString("publicKey").trim()
        val flow = profile.optString("flow").trim()
        require(serverAddress.isNotEmpty()) { "Adresse du serveur absente" }
        require(port in 1..65535) { "Port du serveur invalide" }
        require(runCatching { UUID.fromString(uuid) }.isSuccess) { "Identifiant de compte invalide" }
        require(serverName.isNotEmpty() && publicKey.isNotEmpty()) { "Profil Reality incomplet" }

        val user = JSONObject().put("id", uuid).put("encryption", "none")
        if (flow.isNotEmpty()) user.put("flow", flow)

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
            .put(
                "streamSettings",
                JSONObject()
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
            )
    }
}
