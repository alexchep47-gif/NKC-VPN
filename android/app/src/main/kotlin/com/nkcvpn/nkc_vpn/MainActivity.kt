package com.nkcvpn.nkc_vpn

import android.app.Activity
import android.content.Intent
import android.net.VpnService
import android.os.Build
import android.util.Base64
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.security.SecureRandom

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
                    "generateWgKeypair" -> {
                        try {
                            result.success(generateWgKeypair())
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
                        stopService(Intent(this, NkcVpnService::class.java).apply {
                            action = NkcVpnService.ACTION_STOP
                        })
                        result.success(true)
                    }
                    "isVpnServiceRunning" -> result.success(NkcVpnService.running)
                    else -> result.notImplemented()
                }
            }
    }

    /**
     * Curve25519 keypair compatible WireGuard (clamp + base64 standard).
     * Private key never leaves the device via network — only returned to Flutter isolate.
     */
    private fun generateWgKeypair(): Map<String, String> {
        val private = ByteArray(32)
        SecureRandom().nextBytes(private)
        // WireGuard clamp
        private[0] = (private[0].toInt() and 248).toByte()
        private[31] = (private[31].toInt() and 127).toByte()
        private[31] = (private[31].toInt() or 64).toByte()
        val public = curve25519Base(private)
        return mapOf(
            "privateKey" to Base64.encodeToString(private, Base64.NO_WRAP),
            "publicKey" to Base64.encodeToString(public, Base64.NO_WRAP),
        )
    }

    /** X25519 base point scalar mult (minimal field arith). */
    private fun curve25519Base(privateKey: ByteArray): ByteArray {
        // Use Android's built-in if available via Conscrypt-free path:
        // For reliability we ship a compact donna-style multiply.
        return X25519.scalarMultBase(privateKey)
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
