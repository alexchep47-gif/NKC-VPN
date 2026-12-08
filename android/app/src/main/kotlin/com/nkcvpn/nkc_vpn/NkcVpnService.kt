package com.nkcvpn.nkc_vpn

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Intent
import android.net.VpnService
import android.os.Build
import android.os.IBinder
import android.util.Log
import com.wireguard.android.backend.GoBackend
import com.wireguard.android.backend.Tunnel
import com.wireguard.config.Config
import java.io.ByteArrayInputStream

/** Service VPN WireGuard persistant (foreground). */
class NkcVpnService : VpnService() {
    companion object {
        const val ACTION_STOP = "com.nkcvpn.nkc_vpn.STOP"
        const val EXTRA_CONFIG = "wg_config"
        var running: Boolean = false
            private set
        private const val CHANNEL_ID = "nkc_vpn_service"
        private const val NOTIFICATION_ID = 2001
        private const val TAG = "NkcVpnService"
    }

    private var backend: GoBackend? = null
    private val tunnel = object : Tunnel {
        override fun getName(): String = "nkc"
        override fun onStateChange(newState: Tunnel.State) {
            Log.i(TAG, "tunnel state=$newState")
            running = newState == Tunnel.State.UP
        }
    }

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
        try {
            backend = GoBackend(applicationContext)
        } catch (e: Exception) {
            Log.e(TAG, "GoBackend init failed", e)
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopTunnel()
            running = false
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
            return START_NOT_STICKY
        }

        startForeground(NOTIFICATION_ID, buildNotification())
        val conf = intent?.getStringExtra(EXTRA_CONFIG).orEmpty()
        if (conf.isNotBlank()) {
            startTunnel(conf)
        } else {
            running = true
            Log.w(TAG, "Started without WG config — waiting")
        }
        return START_STICKY
    }

    private fun startTunnel(confText: String) {
        try {
            val config = Config.parse(ByteArrayInputStream(confText.toByteArray(Charsets.UTF_8)))
            val b = backend ?: GoBackend(applicationContext).also { backend = it }
            b.setState(tunnel, Tunnel.State.UP, config)
            running = true
            Log.i(TAG, "WireGuard UP")
        } catch (e: Exception) {
            Log.e(TAG, "Failed to start WireGuard", e)
            running = false
        }
    }

    private fun stopTunnel() {
        try {
            backend?.setState(tunnel, Tunnel.State.DOWN, null)
        } catch (e: Exception) {
            Log.e(TAG, "stop tunnel", e)
        }
        running = false
    }

    override fun onDestroy() {
        stopTunnel()
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = super.onBind(intent)

    private fun buildNotification(): Notification {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
                .setContentTitle("NKC VPN")
                .setContentText("WireGuard actif")
                .setSmallIcon(android.R.drawable.ic_secure)
                .setOngoing(true)
                .setCategory(Notification.CATEGORY_SERVICE)
                .build()
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
                .setContentTitle("NKC VPN")
                .setContentText("WireGuard actif")
                .setSmallIcon(android.R.drawable.ic_secure)
                .setOngoing(true)
                .build()
        }
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(
            NotificationChannel(
                CHANNEL_ID,
                "Service VPN NKC",
                NotificationManager.IMPORTANCE_LOW,
            ),
        )
    }
}
