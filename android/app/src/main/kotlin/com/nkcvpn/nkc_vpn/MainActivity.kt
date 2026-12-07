package com.nkcvpn.nkc_vpn

import android.app.Activity
import android.content.Intent
import android.net.VpnService
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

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
                if (call.method != "requestVpnPermission") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }

                if (pendingVpnPermissionResult != null) {
                    result.error("VPN_PERMISSION_PENDING", "Une demande VPN est déjà en cours.", null)
                    return@setMethodCallHandler
                }

                val prepareIntent = VpnService.prepare(this)
                if (prepareIntent == null) {
                    result.success(true)
                    return@setMethodCallHandler
                }

                pendingVpnPermissionResult = result
                startActivityForResult(prepareIntent, REQUEST_VPN_PERMISSION)
            }
    }

    @Deprecated("Deprecated in Android API, kept for Flutter compatibility")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQUEST_VPN_PERMISSION) return

        pendingVpnPermissionResult?.success(resultCode == Activity.RESULT_OK)
        pendingVpnPermissionResult = null
    }
}
