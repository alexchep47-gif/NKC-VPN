package com.nkcvpn.nkc_vpn

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.TrafficStats
import android.net.VpnService
import android.os.Process
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.File

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "nkc.vpn/permissions"
        private const val SHARE_CHANNEL = "nkc.vpn/share"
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
                    "networkState" -> result.success(networkState())
                    "deviceId" -> result.success(androidId())
                    "updateDirectory" -> result.success(updateDirectory().path)
                    "installUpdate" -> installUpdate(call.argument<String>("path"), result)
                    // The tunnel's sockets belong to this app, so its counters are the tunnel's.
                    "trafficBytes" -> result.success(
                        listOf(
                            TrafficStats.getUidRxBytes(Process.myUid()),
                            TrafficStats.getUidTxBytes(Process.myUid()),
                        )
                    )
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
    }

    /**
     * Internet access of the phone's own networks, the VPN left aside:
     * "online" (validated by Android), "no_internet" (a network without Internet,
     * e.g. mobile data with no plan left), or "offline" (no Wi-Fi, no mobile data).
     */
    private fun networkState(): String {
        val manager = getSystemService(ConnectivityManager::class.java) ?: return "unknown"
        var connected = false
        @Suppress("DEPRECATION")
        for (network in manager.allNetworks) {
            val capabilities = manager.getNetworkCapabilities(network) ?: continue
            if (capabilities.hasTransport(NetworkCapabilities.TRANSPORT_VPN)) continue
            if (!capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)) continue
            connected = true
            if (capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)) return "online"
        }
        return if (connected) "no_internet" else "offline"
    }

    /** Stable for this app on this phone across reinstalls; different on another phone. */
    private fun androidId(): String? {
        val id = Settings.Secure.getString(contentResolver, Settings.Secure.ANDROID_ID)
        // Old emulators all share this value: it identifies nothing.
        return if (id.isNullOrBlank() || id == "9774d56d682e549c") null else id
    }

    private fun updateDirectory(): File = File(cacheDir, "updates").apply { mkdirs() }

    /**
     * Opens Android's installer on a downloaded update, after checking that it is
     * NKC VPN, signed with the same key, and newer. Android checks the signature
     * again; the user confirms in the system dialog.
     */
    private fun installUpdate(path: String?, result: MethodChannel.Result) {
        val file = path?.let { File(it).canonicalFile }
        if (file == null || !file.isFile || file.parentFile != updateDirectory().canonicalFile) {
            result.error("UPDATE_FILE", "Fichier de mise à jour introuvable.", null)
            return
        }
        val problem = updateProblem(file)
        if (problem != null) {
            file.delete()
            result.error("UPDATE_REJECTED", problem, null)
            return
        }
        if (!packageManager.canRequestPackageInstalls()) {
            // One-time permission: "Allow from this source" for NKC VPN.
            startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName")))
            result.success("needs_permission")
            return
        }
        val uri = FileProvider.getUriForFile(this, "$packageName.updates", file)
        val intent = Intent(Intent.ACTION_VIEW)
            .setDataAndType(uri, "application/vnd.android.package-archive")
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
        try {
            startActivity(intent)
            result.success("started")
        } catch (_: ActivityNotFoundException) {
            result.error("UPDATE_INSTALLER", "Installateur Android introuvable.", null)
        }
    }

    private fun updateProblem(file: File): String? {
        val flags = PackageManager.GET_SIGNING_CERTIFICATES
        val update = packageManager.getPackageArchiveInfo(file.path, flags)
            ?: return "Fichier de mise à jour illisible."
        if (update.packageName != packageName) return "Ce fichier n’est pas NKC VPN."
        val installed = packageManager.getPackageInfo(packageName, flags)
        val newSigners = update.signingInfo?.apkContentsSigners?.toSet().orEmpty()
        val ourSigners = installed.signingInfo?.apkContentsSigners?.toSet().orEmpty()
        if (newSigners.isEmpty() || newSigners != ourSigners) return "Signature différente : mise à jour refusée."
        if (update.longVersionCode <= installed.longVersionCode) return "Cette version est déjà installée."
        return null
    }

    /** The hotspot screen has no public action on every phone: fall back to network settings. */
    private fun openHotspotSettings(): Boolean =
        listOf("android.settings.TETHER_SETTINGS", Settings.ACTION_WIRELESS_SETTINGS).any { action ->
            try {
                startActivity(Intent(action))
                true
            } catch (_: ActivityNotFoundException) {
                false
            } catch (_: SecurityException) {
                false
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
