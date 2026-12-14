package com.nkcvpn.nkc_vpn

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.VpnService
import android.system.Os
import android.os.Build
import android.os.ParcelFileDescriptor
import android.util.Log
import go.Seq
import libXray.DialerController
import libXray.LibXray
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID
import java.util.concurrent.Executors

/** Android VPN service that feeds VpnService's TUN descriptor to libXray. */
class NkcVpnService : VpnService() {
    companion object {
        const val ACTION_START = "com.nkcvpn.nkc_vpn.START_XRAY"
        const val ACTION_STOP = "com.nkcvpn.nkc_vpn.STOP_XRAY"
        const val EXTRA_PROFILE = "profile"
        const val CHANNEL_ID = "nkc_vpn_tunnel"
        const val NOTIFICATION_ID = 9107

        @Volatile
        var currentState: String = "disconnected"
        @Volatile
        var lastErrorDetail: String? = null
        @Volatile private var initialTunFd: Int = -1

        fun start(context: Context, profileJson: String) {
            val intent = Intent(context, NkcVpnService::class.java)
                .setAction(ACTION_START)
                .putExtra(EXTRA_PROFILE, profileJson)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        fun stop(context: Context) {
            context.startService(
                Intent(context, NkcVpnService::class.java).setAction(ACTION_STOP)
            )
        }
    }

    private val executor = Executors.newSingleThreadExecutor()
    private var tunnel: ParcelFileDescriptor? = null
    private var xrayStarted = false
    private var controllersRegistered = false

    private val dialerController = object : DialerController {
        override fun protectFd(fd: Long): Boolean = protect(fd.toInt())
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                currentState = "stopping"
                executor.execute {
                    stopTunnelInternal()
                    stopSelf(startId)
                }
            }
            ACTION_START -> {
                lastErrorDetail = null
                if (currentState == "connected" || currentState == "connecting") {
                    return START_NOT_STICKY
                }
                startForeground(NOTIFICATION_ID, buildNotification())
                currentState = "connecting"
                val profile = intent.getStringExtra(EXTRA_PROFILE)
                if (profile.isNullOrBlank()) {
                    failAndStop(startId)
                } else {
                    executor.execute { startTunnel(profile, startId) }
                }
            }
            else -> return START_NOT_STICKY
        }
        return START_NOT_STICKY
    }

    private fun startTunnel(profileJson: String, startId: Int) {
        try {
            val profile = JSONObject(profileJson)
            val connectivity = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
            val underlyingNetwork = connectivity.activeNetwork
                ?: throw IllegalStateException("No active underlying network")
            val builder = Builder()
                .setSession("NKC VPN — Xray")
                .setUnderlyingNetworks(arrayOf(underlyingNetwork))
                .setMtu(1420)
                .addAddress("10.255.0.1", 32)
                .addAddress("fd00:6e6b:63::1", 128)
                .addRoute("0.0.0.0", 0)
                // Android hotspot ranges. These routes keep them explicit in the
                // VPN builder; actual tethering forwarding/NAT remains OS-controlled.
                .addRoute("192.168.43.0", 24)
                .addRoute("192.168.49.0", 24)
                .addRoute("::", 0)
                .addDnsServer("1.1.1.1")
                .addDnsServer("2606:4700:4700::1111")
            tunnel = builder.establish()
                ?: throw IllegalStateException("Android did not create a TUN descriptor")

            if (initialTunFd == -1) {
                initialTunFd = tunnel!!.fd
                Os.setenv("xray.tun.fd", initialTunFd.toString(), true)
                Os.setenv("XRAY_TUN_FD", initialTunFd.toString(), true)
            } else if (tunnel!!.fd != initialTunFd) {
                Os.dup2(tunnel!!.fileDescriptor, initialTunFd)
            }

            Seq.setContext(applicationContext)
            if (!controllersRegistered) {
                LibXray.registerDialerController(dialerController)
                LibXray.registerListenerController(dialerController)
                controllersRegistered = true
            }
            val xrayJson = buildXrayConfig(profile, initialTunFd)
            val response = invoke("runXray", xrayJson)
            if (!response.optBoolean("success", false)) {
                val errDetail = response.optString("error", response.optString("message", "unknown")).take(500)
                throw IllegalStateException("libXray rejected: $errDetail")
            }
            xrayStarted = true

            var running = false
            for (attempt in 0 until 30) {
                Thread.sleep(200)
                running = invoke("getXrayState").optJSONObject("data")
                    ?.optBoolean("running", false) ?: false
                if (running) break
            }
            if (!running) throw IllegalStateException("Xray did not enter running state")
            currentState = "connected"
        } catch (error: Exception) {
            lastErrorDetail = "${error.javaClass.simpleName}: ${error.message ?: "unknown"}"
            Log.e("NkcVpnService", "Tunnel startup failed ($lastErrorDetail)")
            stopTunnelInternal()
            currentState = "error"
            stopSelf(startId)
        }
    }

    private fun buildXrayConfig(profile: JSONObject, tunFd: Int): String {
        val host = profile.optString("serverHost").trim()
        val port = profile.optInt("serverPort", 0)
        val uuid = profile.optString("uuid").trim()
        val serverName = profile.optString("serverName").trim()
        val publicKey = profile.optString("publicKey").trim()
        val shortId = profile.optString("shortId").trim()
        val flow = profile.optString("flow", "xtls-rprx-vision").trim()
        val fingerprint = profile.optString("fingerprint", "chrome").trim()

        require(host.isNotEmpty() && !host.any { it.isWhitespace() })
        require(port in 1..65535)
        UUID.fromString(uuid)
        require(serverName.isNotEmpty() && publicKey.isNotEmpty())

        val user = JSONObject()
            .put("id", uuid)
            .put("encryption", "none")
        if (flow.isNotEmpty()) user.put("flow", flow)

        val reality = JSONObject()
            .put("show", false)
            .put("fingerprint", fingerprint.ifEmpty { "chrome" })
            .put("serverName", serverName)
            .put("publicKey", publicKey)
            .put("shortId", shortId)
            .put("spiderX", "")

        val vlessOutbound = JSONObject()
            .put("tag", "nkc-proxy")
            .put("protocol", "vless")
            .put(
                "settings",
                JSONObject().put(
                    "vnext",
                    JSONArray().put(
                        JSONObject()
                            .put("address", host)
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
                    .put("realitySettings", reality)
            )

        return JSONObject()
            .put("log", JSONObject().put("loglevel", "warning"))
            .put(
                "dns",
                JSONObject().put(
                    "servers",
                    JSONArray().put("1.1.1.1").put("8.8.8.8")
                )
            )
            .put(
                "routing",
                JSONObject()
                    .put("domainStrategy", "AsIs")
                    .put(
                        "rules",
                        JSONArray().put(
                            JSONObject()
                                .put("type", "field")
                                .put("outboundTag", "nkc-proxy")
                                .put("network", "tcp,udp")
                        )
                    )
            )
            .put(
                "inbounds",
                JSONArray().put(
                    JSONObject()
                        .put("tag", "nkc-tun-in")
                        .put("protocol", "tun")
                        .put(
                            "settings",
                            JSONObject().put("mtu", 1420)
                        )
                )
            )
            .put("outbounds", JSONArray().put(vlessOutbound))
            .toString()
    }

    private fun invoke(method: String, xrayJson: String? = null): JSONObject {
        val envelope = JSONObject()
            .put("apiVersion", 3)
            .put("method", method)
        if (xrayJson != null) {
            filesDir.mkdirs()
            envelope.put(
                "payload",
                JSONObject()
                    .put("datDir", filesDir.absolutePath)
                    .put("xrayJson", xrayJson)
            )
        }
        return JSONObject(LibXray.invoke(envelope.toString()))
    }

    private fun stopTunnelInternal() {
        if (xrayStarted) {
            try {
                invoke("stopXray")
            } catch (_: Exception) {
                // Do not log configuration, UUID, or libXray response text.
            }
            xrayStarted = false
        }
        try {
            tunnel?.close()
        } catch (_: Exception) {
            // Descriptor is also closed by Android when the service is destroyed.
        }
        tunnel = null
        currentState = "disconnected"
        stopForeground(STOP_FOREGROUND_REMOVE)
    }

    private fun failAndStop(startId: Int) {
        currentState = "error"
        executor.execute {
            stopTunnelInternal()
            stopSelf(startId)
        }
    }

    private fun buildNotification(): Notification {
        val manager = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL_ID, "NKC VPN", NotificationManager.IMPORTANCE_LOW)
            )
        }
        val openApp = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
                .setSmallIcon(android.R.drawable.stat_sys_warning)
                .setContentTitle("NKC VPN")
                .setContentText("Tunnel sécurisé en cours")
                .setOngoing(true)
                .setContentIntent(openApp)
                .build()
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
                .setSmallIcon(android.R.drawable.stat_sys_warning)
                .setContentTitle("NKC VPN")
                .setContentText("Tunnel sécurisé en cours")
                .setOngoing(true)
                .setContentIntent(openApp)
                .build()
        }
    }

    override fun onRevoke() {
        currentState = "stopping"
        executor.execute { stopTunnelInternal() }
        super.onRevoke()
    }

    override fun onDestroy() {
        if (xrayStarted || tunnel != null) stopTunnelInternal()
        executor.shutdownNow()
        super.onDestroy()
    }
}
