package com.nkcvpn.nkc_vpn

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.VpnService
import android.os.Build
import android.os.ParcelFileDescriptor
import android.util.Log
import go.Seq
import libXray.DialerController
import libXray.LibXray
import org.json.JSONArray
import org.json.JSONObject
import java.net.DatagramSocket
import java.net.HttpURLConnection
import java.net.Inet4Address
import java.net.URL
import java.util.concurrent.Executors

/** Android VPN service that feeds VpnService's TUN descriptor to libXray. */
class NkcVpnService : VpnService() {
    companion object {
        const val ACTION_START = "com.nkcvpn.nkc_vpn.START_XRAY"
        const val ACTION_STOP = "com.nkcvpn.nkc_vpn.STOP_XRAY"
        const val EXTRA_PROFILE = "profile"
        const val CHANNEL_ID = "nkc_vpn_tunnel"
        const val NOTIFICATION_ID = 9107

        private const val TAG = "NkcVpnService"
        private const val PROBE_URL = "https://www.gstatic.com/generate_204"
        private const val PROBE_TIMEOUT_SECONDS = 12
        private const val INTERNET_ATTEMPTS = 3

        @Volatile
        var currentState: String = "disconnected"
            private set

        @Volatile
        var lastErrorDetail: String? = null
            private set

        @Volatile
        private var activeService: NkcVpnService? = null
        private var controllersRegistered = false

        /**
         * Keeps Xray's own sockets out of the tunnel. libXray stores the callback
         * for the life of the process, so it must not capture one service instance.
         */
        private val socketProtector = object : DialerController {
            override fun protectFd(fd: Long): Boolean =
                activeService?.protect(fd.toInt()) ?: false
        }

        @Synchronized
        private fun registerControllers() {
            if (controllersRegistered) return
            LibXray.registerDialerController(socketProtector)
            LibXray.registerListenerController(socketProtector)
            controllersRegistered = true
        }

        fun start(context: Context, profileJson: String) {
            // Set before returning: the app polls the state right after this call
            // and must not read the result of the previous attempt.
            if (currentState != "connected") {
                currentState = "connecting"
                lastErrorDetail = null
            }
            val intent = Intent(context, NkcVpnService::class.java)
                .setAction(ACTION_START)
                .putExtra(EXTRA_PROFILE, profileJson)
            try {
                context.startForegroundService(intent)
            } catch (error: RuntimeException) {
                currentState = "disconnected"
                throw error
            }
        }

        fun stop(context: Context) {
            if (currentState == "disconnected") return
            context.startService(
                Intent(context, NkcVpnService::class.java).setAction(ACTION_STOP)
            )
        }
    }

    /** Failure whose message can be shown as is to the customer. */
    private class TunnelException(message: String) : Exception(message)

    private val executor = Executors.newSingleThreadExecutor()
    private var tunnel: ParcelFileDescriptor? = null
    private var xrayStarted = false

    @Volatile
    private var stopRequested = false

    override fun onCreate() {
        super.onCreate()
        activeService = this
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                stopRequested = true
                currentState = "stopping"
                executor.execute {
                    stopTunnelInternal()
                    currentState = "disconnected"
                    stopSelf(startId)
                }
            }
            ACTION_START -> {
                startForeground(NOTIFICATION_ID, buildNotification("Connexion en cours…"))
                stopRequested = false
                val profile = intent.getStringExtra(EXTRA_PROFILE).orEmpty()
                executor.execute { if (!xrayStarted) startTunnel(profile, startId) }
            }
            else -> stopSelf(startId)
        }
        return START_NOT_STICKY
    }

    private fun startTunnel(profileJson: String, startId: Int) {
        currentState = "connecting"
        try {
            val profile = JSONObject(profileJson)
            Seq.setContext(applicationContext)
            registerControllers()
            checkSocketsCanBypassTunnel()

            // Both steps happen before the VPN exists: once it is up, resolving the
            // server's own name would go through the tunnel that needs the answer.
            val serverAddress = resolveServer(profile.optString("serverHost").trim())
            checkServerAcceptsAccount(profile, serverAddress)
            Log.i(TAG, "step: server accepted the account")
            abortIfStopped()

            val descriptor = openTun()
            tunnel = descriptor
            Log.i(TAG, "step: TUN established")
            val started = invoke(
                "runXray",
                JSONObject().put("xrayJson", XrayConfig.tunnel(
                        profile,
                        serverAddress,
                        descriptor.fd,
                        verbose = (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0,
                    ))
            )
            if (!started.optBoolean("success", false)) {
                throw TunnelException("Le moteur VPN a refusé la configuration : ${errorOf(started)}")
            }
            xrayStarted = true
            Log.i(TAG, "step: Xray running")
            abortIfStopped()
            checkInternetThroughTunnel()
            Log.i(TAG, "step: Internet reachable through the tunnel")

            currentState = "connected"
            getSystemService(NotificationManager::class.java)
                .notify(NOTIFICATION_ID, buildNotification("Tunnel sécurisé actif"))
        } catch (error: Exception) {
            val stopped = stopRequested
            if (!stopped) {
                lastErrorDetail = when (error) {
                    is TunnelException, is IllegalArgumentException -> error.message
                    else -> "${error.javaClass.simpleName}: ${error.message ?: "erreur inconnue"}"
                }
                Log.e(TAG, "Tunnel startup failed ($lastErrorDetail)")
            }
            stopTunnelInternal()
            currentState = if (stopped) "disconnected" else "error"
            stopSelf(startId)
        }
    }

    private fun abortIfStopped() {
        if (stopRequested) throw TunnelException("Connexion annulée")
    }

    /** Xray's own connection must stay outside the VPN; Android allows it only to the approved app. */
    private fun checkSocketsCanBypassTunnel() {
        val allowed = DatagramSocket().use { protect(it) }
        if (!allowed) {
            throw TunnelException("Android n’a pas autorisé NKC VPN. Accepte la demande de connexion VPN puis réessaie.")
        }
    }

    /** Resolves the VPN server with the phone's normal network. */
    private fun resolveServer(host: String): String {
        if (host.isEmpty() || host.any { it.isWhitespace() }) {
            throw TunnelException("Adresse du serveur VPN absente du profil.")
        }
        val network = getSystemService(ConnectivityManager::class.java).activeNetwork
            ?: throw TunnelException("Aucune connexion Internet. Active les données mobiles ou le Wi‑Fi.")
        val addresses = try {
            network.getAllByName(host)
        } catch (_: java.net.UnknownHostException) {
            throw TunnelException("Serveur VPN introuvable ($host). Vérifie ta connexion Internet.")
        }
        val address = addresses.firstOrNull { it is Inet4Address } ?: addresses.first()
        return address.hostAddress ?: throw TunnelException("Serveur VPN introuvable ($host).")
    }

    /**
     * Sends one real request through the server before announcing anything.
     * Without it, an account unknown to the server looks "connected" with no Internet.
     */
    private fun checkServerAcceptsAccount(profile: JSONObject, serverAddress: String) {
        val item = JSONObject()
            .put("xrayJson", XrayConfig.probe(profile, serverAddress))
            .put("outboundTag", XrayConfig.PROXY_TAG)
        val response = invoke(
            "pingBatch",
            JSONObject()
                .put("configs", JSONArray().put(item))
                .put("timeout", PROBE_TIMEOUT_SECONDS)
                .put("url", PROBE_URL)
        )
        if (!response.optBoolean("success", false)) {
            throw TunnelException("Test du serveur VPN impossible : ${errorOf(response)}")
        }
        val result = response.optJSONObject("data")?.optJSONArray("results")?.optJSONObject(0)
        if (result?.optBoolean("success", false) != true) {
            val detail = result?.optString("error").orEmpty().take(200)
            throw TunnelException("Le serveur VPN ne répond pas ou refuse ce compte. [$detail]")
        }
    }

    private fun openTun(): ParcelFileDescriptor {
        // IPv4 only. With no IPv6 address, route or DNS, Android blocks IPv6 for the
        // apps: nothing leaks outside the tunnel and they fall back to IPv4 at once.
        val builder = Builder()
            .setSession("NKC VPN")
            .setMtu(XrayConfig.MTU)
            .addAddress("10.255.0.1", 30)
            .addRoute("0.0.0.0", 0)
            // Answered by Xray inside the tunnel, which asks 1.1.1.1 over TCP through the server.
            .addDnsServer(XrayConfig.TUN_DNS)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) builder.setMetered(false)
        return builder.establish()
            ?: throw TunnelException("Android a refusé d’ouvrir le VPN. Autorise NKC VPN puis réessaie.")
    }

    /** Confirms that DNS and HTTPS really work from the phone, through the VPN. */
    private fun checkInternetThroughTunnel() {
        val url = URL(PROBE_URL)
        repeat(INTERNET_ATTEMPTS) {
            abortIfStopped()
            val network = waitForVpnNetwork()
            val connection = (network?.openConnection(url) ?: url.openConnection()) as HttpURLConnection
            try {
                connection.connectTimeout = 8000
                connection.readTimeout = 8000
                connection.useCaches = false
                if (connection.responseCode in 200..399) return
            } catch (error: java.io.IOException) {
                Log.w(TAG, "Internet check failed (${error.javaClass.simpleName})")
            } finally {
                connection.disconnect()
            }
            Thread.sleep(500)
        }
        throw TunnelException("Le serveur répond, mais Internet ne passe pas dans le tunnel.")
    }

    @Suppress("DEPRECATION") // allNetworks has no synchronous replacement.
    private fun waitForVpnNetwork(): Network? {
        val manager = getSystemService(ConnectivityManager::class.java)
        repeat(15) {
            manager.allNetworks.firstOrNull { network ->
                manager.getNetworkCapabilities(network)
                    ?.hasTransport(NetworkCapabilities.TRANSPORT_VPN) == true
            }?.let { return it }
            Thread.sleep(200)
        }
        return null
    }

    private fun invoke(method: String, payload: JSONObject? = null): JSONObject {
        val envelope = JSONObject().put("apiVersion", 3).put("method", method)
        if (payload != null) envelope.put("payload", payload)
        return JSONObject(LibXray.invoke(envelope.toString()))
    }

    private fun errorOf(response: JSONObject): String =
        response.optString("error").ifEmpty { "erreur inconnue" }.take(300)

    @Synchronized
    private fun stopTunnelInternal() {
        if (xrayStarted) {
            try {
                Log.i(TAG, "step: stopping Xray")
                invoke("stopXray")
                Log.i(TAG, "step: Xray stopped")
            } catch (error: Exception) {
                // Do not log configuration, UUID, or libXray response text.
                Log.w(TAG, "stopXray failed (${error.javaClass.simpleName})")
            }
            xrayStarted = false
        }
        try {
            tunnel?.close()
        } catch (_: java.io.IOException) {
            // Descriptor is also closed by Android when the service is destroyed.
        }
        tunnel = null
        stopForeground(STOP_FOREGROUND_REMOVE)
    }

    private fun buildNotification(text: String): Notification {
        val manager = getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL_ID, "NKC VPN", NotificationManager.IMPORTANCE_LOW)
        )
        val openApp = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        return Notification.Builder(this, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.ic_lock_lock)
            .setContentTitle("NKC VPN")
            .setContentText(text)
            .setOngoing(true)
            .setContentIntent(openApp)
            .build()
    }

    /** The user turned the VPN off in Android settings, or another VPN took over. */
    override fun onRevoke() {
        stopRequested = true
        currentState = "stopping"
        executor.execute {
            stopTunnelInternal()
            currentState = "disconnected"
            stopSelf()
        }
    }

    override fun onDestroy() {
        stopRequested = true
        executor.shutdown()
        if (xrayStarted || tunnel != null) {
            stopTunnelInternal()
            currentState = "disconnected"
        }
        if (activeService === this) activeService = null
        super.onDestroy()
    }
}
