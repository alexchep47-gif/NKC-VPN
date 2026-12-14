package com.nkcvpn.nkc_vpn

import android.app.Activity
import android.content.Intent
import android.net.VpnService
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "nkc.vpn/permissions"
        private const val REQUEST_VPN_PERMISSION = 4101
    }

    private var pendingVpnPermissionResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "requestVpnPermission" -> requestVpnPermission(result)
                    "startTunnel" -> startTunnel(call.argument<Map<String, Any?>>("profile"), result)
                    "stopTunnel" -> {
                        NkcVpnService.stop(this)
                        result.success(true)
                    }
                    "tunnelState" -> result.success(NkcVpnService.currentState)
                    "tunnelError" -> result.success(NkcVpnService.lastErrorDetail)
                    else -> result.notImplemented()
                }
            }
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

    private fun startTunnel(profile: Map<String, Any?>?, result: MethodChannel.Result) {
        if (profile == null || profile.isEmpty()) {
            result.error("VPN_PROFILE_MISSING", "Profil Xray absent.", null)
            return
        }
        if (VpnService.prepare(this) != null) {
            result.error("VPN_PERMISSION_REQUIRED", "Autorisation VPN requise.", null)
            return
        }
        try {
            NkcVpnService.start(this, JSONObject(profile).toString())
            result.success(true)
        } catch (_: Exception) {
            result.error("VPN_START_FAILED", "Le service VPN n’a pas pu démarrer.", null)
        }
    }

    @Deprecated("Deprecated Android callback retained for Flutter VPN consent flow")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQUEST_VPN_PERMISSION) return
        pendingVpnPermissionResult?.success(resultCode == Activity.RESULT_OK)
        pendingVpnPermissionResult = null
    }
}
