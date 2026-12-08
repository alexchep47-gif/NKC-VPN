package com.nkcvpn.nkc_vpn

import android.app.Activity
import android.content.Intent
import android.net.VpnService
import android.os.Build
import android.provider.Settings
import com.wireguard.crypto.KeyPair
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "nkc.vpn/permissions"
        private const val REQUEST_VPN_PERMISSION = 4101
        private const val ACTION_TETHER_SETTINGS = "android.settings.TETHER_SETTINGS"
    }

    private var pendingVpnPermissionResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "openHotspotSettings" -> result.success(openHotspotSettings())
                    "requestVpnPermission" -> requestVpnPermission(result)
                    "generateWgKeypair" -> {
                        try {
                            val kp = KeyPair()
                            result.success(
                                mapOf(
                                    "privateKey" to kp.privateKey.toBase64(),
                                    "publicKey" to kp.publicKey.toBase64(),
                                ),
                            )
                        } catch (e: Exception) {
                            result.error("WG_KEYGEN", e.message, null)
                        }
                    }
                    "startVpnService" -> {
                        val config = call.argument<String>("config") ?: ""
                        val serviceIntent = Intent(this, NkcVpnService::class.java).apply {
                            putExtra(NkcVpnService.EXTRA_CONFIG, config)
                        }
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            startForegroundService(serviceIntent)
                        } else {
                            startService(serviceIntent)
                        }
                        result.success(true)
                    }
                    "stopVpnService" -> {
                        stopService(
                            Intent(this, NkcVpnService::class.java).apply {
                                action = NkcVpnService.ACTION_STOP
                            },
                        )
                        result.success(true)
                    }
                    "isVpnServiceRunning" -> result.success(NkcVpnService.running)
                    else -> result.notImplemented()
                }
            }
    }

    private fun openHotspotSettings(): Boolean {
        val actions = listOf(
            ACTION_TETHER_SETTINGS,
            Settings.ACTION_WIRELESS_SETTINGS,
            Settings.ACTION_SETTINGS,
        )
        for (action in actions) {
            try {
                startActivity(Intent(action))
                return true
            } catch (_: Exception) {
                // Try the next system settings screen on devices with vendor-specific routing.
            }
        }
        return false
    }

    private fun requestVpnPermission(result: MethodChannel.Result) {
        if (pendingVpnPermissionResult != null) {
            result.error("VPN_PERMISSION_PENDING", "Une demande VPN est déjà en cours.", null)
            return
        }
        val prepareIntent = VpnService.prepare(this)
        if (prepareIntent == null) {
            result.success(true)
            return
        }
        pendingVpnPermissionResult = result
        @Suppress("DEPRECATION")
        startActivityForResult(prepareIntent, REQUEST_VPN_PERMISSION)
    }

    @Deprecated("Deprecated in Android API, kept for Flutter compatibility")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQUEST_VPN_PERMISSION) return
        pendingVpnPermissionResult?.success(resultCode == Activity.RESULT_OK)
        pendingVpnPermissionResult = null
    }
}
