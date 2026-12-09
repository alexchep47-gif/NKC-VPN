package com.nkcvpn.nkc_vpn

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.VpnService
import android.os.Bundle
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "nkc.vpn/permissions"
        private const val SHARE_CHANNEL = "nkc.vpn/share"
        private const val STAGE_CHANNEL = "nkc.vpn/stages"
        private const val REQUEST_VPN_PERMISSION = 4101
    }

    private val vpnExecutor = Executors.newSingleThreadExecutor()
    private var pendingVpnPermissionResult: MethodChannel.Result? = null
    @Volatile private var stageEventSink: EventChannel.EventSink? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "requestVpnPermission" -> requestVpnPermission(result)
                    "getWireGuardPublicKey" -> vpnExecutor.execute {
                        try {
                            result.success(WireGuardTunnelManager.publicKey(applicationContext))
                        } catch (error: Exception) {
                            result.error("WIREGUARD_KEY_FAILED", error.message, null)
                        }
                    }
                    "startWireGuardTunnel" -> {
                        val configuration = call.arguments as? Map<*, *>
                        if (configuration == null) {
                            result.error("WIREGUARD_CONFIG_INVALID", "Configuration manquante.", null)
                        } else {
                            vpnExecutor.execute {
                                try {
                                    result.success(
                                        WireGuardTunnelManager.start(applicationContext, configuration),
                                    )
                                } catch (error: Exception) {
                                    result.error(
                                        "WIREGUARD_START_FAILED",
                                        error.message ?: "Échec du démarrage WireGuard.",
                                        null,
                                    )
                                }
                            }
                        }
                    }
                    "stopVpnService" -> vpnExecutor.execute {
                        try {
                            WireGuardTunnelManager.stop(applicationContext)
                            result.success(null)
                        } catch (error: Exception) {
                            result.error("WIREGUARD_STOP_FAILED", error.message, null)
                        }
                    }
                    "isVpnServiceRunning" -> result.success(
                        WireGuardTunnelManager.isRunning(applicationContext),
                    )
                    "latestWireGuardHandshakeEpochMillis" -> vpnExecutor.execute {
                        result.success(WireGuardTunnelManager.latestHandshakeEpochMillis())
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SHARE_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "openHotspotSettings" -> result.success(openHotspotSettings())
                    else -> result.notImplemented()
                }
            }
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, STAGE_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                    stageEventSink = events
                    WireGuardTunnelManager.setStageListener { stage ->
                        runOnUiThread { stageEventSink?.success(stage) }
                    }
                }

                override fun onCancel(arguments: Any?) {
                    stageEventSink = null
                    WireGuardTunnelManager.setStageListener(null)
                }
            })
    }

    private fun openHotspotSettings(): Boolean {
        val actions = listOf(
            "android.settings.TETHER_SETTINGS",
            Settings.ACTION_WIRELESS_SETTINGS,
            Settings.ACTION_SETTINGS,
        )
        for (action in actions) {
            try {
                startActivity(Intent(action))
                return true
            } catch (_: ActivityNotFoundException) {
                // Try the next system settings screen.
            } catch (_: SecurityException) {
                // Try a less specific system settings screen.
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
        startActivityForResult(prepareIntent, REQUEST_VPN_PERMISSION)
    }

    @Deprecated("Deprecated in Android API, kept for Flutter compatibility")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: android.content.Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQUEST_VPN_PERMISSION) return

        pendingVpnPermissionResult?.success(resultCode == Activity.RESULT_OK)
        pendingVpnPermissionResult = null
    }

    override fun onDestroy() {
        stageEventSink = null
        WireGuardTunnelManager.setStageListener(null)
        vpnExecutor.shutdown()
        super.onDestroy()
    }
}
