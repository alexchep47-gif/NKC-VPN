package com.nkcvpn.nkc_vpn

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Intent
import android.net.VpnService
import android.os.Build
import android.os.IBinder

/** Service natif persistant : le tunnel réel sera branché sur la configuration serveur. */
class NkcVpnService : VpnService() {
    companion object {
        const val ACTION_STOP = "com.nkcvpn.nkc_vpn.STOP"
        var running: Boolean = false
            private set
        private const val CHANNEL_ID = "nkc_vpn_service"
        private const val NOTIFICATION_ID = 2001
    }

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            running = false
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
            return START_NOT_STICKY
        }

        startForeground(NOTIFICATION_ID, buildNotification())
        running = true
        // START_STICKY garde le processus VPN vivant si l’application Flutter est
        // retirée des récents ou si Android récupère temporairement sa mémoire.
        // Le tunnel réseau ne doit être établi qu’après branchement d’un protocole
        // et d’un endpoint valides dans la configuration NKC.
        return START_STICKY
    }

    override fun onDestroy() {
        running = false
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = super.onBind(intent)

    private fun buildNotification(): Notification {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
                .setContentTitle("NKC VPN")
                .setContentText("Protection VPN active")
                .setSmallIcon(android.R.drawable.ic_secure)
                .setOngoing(true)
                .setCategory(Notification.CATEGORY_SERVICE)
                .build()
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
                .setContentTitle("NKC VPN")
                .setContentText("Protection VPN active")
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
