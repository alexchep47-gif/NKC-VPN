package com.nkcvpn.nkc_vpn

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Test
import java.io.File

class XrayConfigTest {
    private val reality = JSONObject()
        .put("serverHost", "vpn.example")
        .put("serverPort", 8444)
        .put("uuid", "11111111-2222-4333-8444-555555555555")
        .put("flow", "xtls-rprx-vision")
        .put("security", "reality")
        .put("transport", "tcp")
        .put("serverName", "site.example")
        .put("publicKey", "Z2V0LXJlYWwta2V5LWZyb20tdGhlLXNlcnZlci0xMjM")
        .put("shortId", "0123456789abcdef")
        .put("fingerprint", "chrome")

    private fun orange() = JSONObject(reality.toString())
        .put("serverHost", "ws.example")
        .put("serverPort", 80)
        .put("flow", "")
        .put("security", "tls")
        .put("transport", "ws")
        .put("serverName", "ws.example")
        .put("path", "/secret-path")
        .put("host", "ws.example")

    private fun proxy(config: String) = JSONObject(config).getJSONArray("outbounds").getJSONObject(0)

    @Test
    fun realityKeepsVisionOnRawTcp() {
        val outbound = proxy(XrayConfig.probe(reality, "203.0.113.1"))
        val stream = outbound.getJSONObject("streamSettings")
        assertEquals("raw", stream.getString("network"))
        assertEquals("reality", stream.getString("security"))
        val user = outbound.getJSONObject("settings").getJSONArray("vnext").getJSONObject(0)
            .getJSONArray("users").getJSONObject(0)
        assertEquals("xtls-rprx-vision", user.getString("flow"))
        save("reality", XrayConfig.probe(reality, "203.0.113.1"))
    }

    @Test
    fun webSocketGoesThroughVerifiedTlsWithoutVision() {
        val config = XrayConfig.tunnel(orange(), "203.0.113.1", tunFd = 42)
        val outbound = proxy(config)
        val server = outbound.getJSONObject("settings").getJSONArray("vnext").getJSONObject(0)
        assertEquals("203.0.113.1", server.getString("address"))
        assertEquals(80, server.getInt("port"))
        assertFalse(server.getJSONArray("users").getJSONObject(0).has("flow"))
        val stream = outbound.getJSONObject("streamSettings")
        assertEquals("ws", stream.getString("network"))
        assertEquals("tls", stream.getString("security"))
        val tls = stream.getJSONObject("tlsSettings")
        assertEquals("ws.example", tls.getString("serverName"))
        assertFalse("certificate checks are never skipped", tls.has("allowInsecure"))
        assertEquals("http/1.1", tls.getJSONArray("alpn").getString(0))
        val ws = stream.getJSONObject("wsSettings")
        assertEquals("/secret-path", ws.getString("path"))
        assertEquals("ws.example", ws.getString("host"))
        save("websocket", config)
    }

    @Test
    fun webSocketWithoutTlsOrPathIsRefused() {
        assertThrows(IllegalArgumentException::class.java) {
            XrayConfig.probe(orange().put("security", "none"), "203.0.113.1")
        }
        assertThrows(IllegalArgumentException::class.java) {
            XrayConfig.probe(orange().put("path", ""), "203.0.113.1")
        }
    }

    /** Kept for CI, which checks each file with the real Xray (`xray run -test`). */
    private fun save(name: String, config: String) {
        val folder = System.getProperty("nkc.configDir") ?: return
        File(folder).apply { mkdirs() }.resolve("$name.json").writeText(config)
    }
}
