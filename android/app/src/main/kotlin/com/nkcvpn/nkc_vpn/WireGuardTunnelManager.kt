package com.nkcvpn.nkc_vpn

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import com.wireguard.android.backend.GoBackend
import com.wireguard.android.backend.Statistics
import com.wireguard.android.backend.Tunnel
import com.wireguard.config.Config
import com.wireguard.crypto.Key
import com.wireguard.crypto.KeyPair
import java.io.BufferedReader
import java.io.StringReader
import java.nio.charset.StandardCharsets
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** Owns the real userspace WireGuard tunnel and keeps the client private key encrypted. */
object WireGuardTunnelManager {
    private const val PREFS = "nkc_wireguard_secure"
    private const val PRIVATE_KEY_CIPHERTEXT = "private_key_ciphertext"
    private const val KEY_ALIAS = "com.nkcvpn.wireguard.aes"
    private const val TUNNEL_NAME = "nkc-vpn"

    @Volatile private var backend: GoBackend? = null
    @Volatile private var running = false
    @Volatile private var stageListener: ((String) -> Unit)? = null

    private val tunnel = object : Tunnel {
        override fun getName(): String = TUNNEL_NAME

        override fun onStateChange(newState: Tunnel.State) {
            running = newState == Tunnel.State.UP
            emitStage(if (running) "connecting" else "disconnected")
        }
    }

    @Synchronized
    fun publicKey(context: Context): String {
        val privateKey = loadOrCreatePrivateKey(context)
        return KeyPair(Key.fromBase64(privateKey)).publicKey.toBase64()
    }

    @Synchronized
    fun start(context: Context, parameters: Map<*, *>): Boolean {
        val privateKey = loadOrCreatePrivateKey(context)
        val configuration = buildConfiguration(privateKey, parameters)
        val parsed = Config.parse(BufferedReader(StringReader(configuration)))
        val state = getBackend(context).setState(tunnel, Tunnel.State.UP, parsed)
        running = state == Tunnel.State.UP
        emitStage(if (running) "connecting" else "disconnected")
        return running
    }

    @Synchronized
    fun stop(context: Context): Boolean {
        val current = backend
        emitStage("disconnecting")
        if (current != null && current.getState(tunnel) == Tunnel.State.UP) {
            current.setState(tunnel, Tunnel.State.DOWN, null)
        }
        running = false
        emitStage("disconnected")
        return true
    }

    fun isRunning(context: Context): Boolean {
        val current = backend ?: return false
        return try {
            current.getState(tunnel) == Tunnel.State.UP
        } catch (_: Exception) {
            running
        }
    }

    fun setStageListener(listener: ((String) -> Unit)?) {
        stageListener = listener
        listener?.invoke(if (isRunningState()) "connecting" else "disconnected")
    }

    private fun isRunningState(): Boolean {
        val current = backend ?: return running
        return try {
            current.getState(tunnel) == Tunnel.State.UP
        } catch (_: Exception) {
            running
        }
    }

    private fun emitStage(stage: String) {
        stageListener?.invoke(stage)
    }

    fun latestHandshakeEpochMillis(): Long {
        val current = backend ?: return 0L
        return try {
            if (current.getState(tunnel) != Tunnel.State.UP) return 0L
            val statistics: Statistics = current.getStatistics(tunnel)
            val handshake = statistics.peers()
                .mapNotNull { peerKey -> statistics.peer(peerKey)?.latestHandshakeEpochMillis() }
                .maxOrNull() ?: 0L
            if (handshake > 0L) emitStage("connected")
            handshake
        } catch (_: Exception) {
            0L
        }
    }

    private fun getBackend(context: Context): GoBackend {
        return backend ?: synchronized(this) {
            backend ?: GoBackend(context.applicationContext).also { backend = it }
        }
    }

    private fun loadOrCreatePrivateKey(context: Context): String {
        val preferences = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val encrypted = preferences.getString(PRIVATE_KEY_CIPHERTEXT, null)
        if (encrypted != null) return decryptPrivateKey(encrypted)

        val privateKey = KeyPair().privateKey.toBase64()
        val saved = preferences.edit()
            .putString(PRIVATE_KEY_CIPHERTEXT, encryptPrivateKey(privateKey))
            .commit()
        check(saved) { "Impossible de sauvegarder la clé WireGuard sur l’appareil." }
        return privateKey
    }

    private fun secretKey(): SecretKey {
        val keyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        val existing = keyStore.getKey(KEY_ALIAS, null) as? SecretKey
        if (existing != null) return existing

        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        generator.init(
            KeyGenParameterSpec.Builder(
                KEY_ALIAS,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
            )
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setRandomizedEncryptionRequired(true)
                .build(),
        )
        return generator.generateKey()
    }

    private fun encryptPrivateKey(privateKey: String): String {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, secretKey())
        val plaintext = privateKey.toByteArray(StandardCharsets.UTF_8)
        val ciphertext = cipher.doFinal(plaintext)
        val combined = cipher.iv + ciphertext
        return Base64.encodeToString(combined, Base64.NO_WRAP)
    }

    private fun decryptPrivateKey(encoded: String): String {
        val combined = Base64.decode(encoded, Base64.NO_WRAP)
        require(combined.size > 12) { "Clé WireGuard locale invalide." }
        val iv = combined.copyOfRange(0, 12)
        val ciphertext = combined.copyOfRange(12, combined.size)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, secretKey(), GCMParameterSpec(128, iv))
        val plaintext = cipher.doFinal(ciphertext)
        val value = String(plaintext, StandardCharsets.UTF_8)
        Key.fromBase64(value)
        return value
    }

    private fun buildConfiguration(privateKey: String, parameters: Map<*, *>): String {
        val serverHost = requiredString(parameters, "serverHost")
        require(serverHost.none { it.isWhitespace() || it == '\n' || it == '\r' }) {
            "Nom d’hôte WireGuard invalide."
        }
        require(serverHost.matches(Regex("[A-Za-z0-9.-]+")) ||
            serverHost.matches(Regex("[0-9A-Fa-f:]+"))) {
            "Nom d’hôte WireGuard invalide."
        }
        val serverPort = requiredInt(parameters, "serverPort")
        require(serverPort in 1..65535) { "Port WireGuard invalide." }
        val serverPublicKey = Key.fromBase64(requiredString(parameters, "serverPublicKey")).toBase64()
        val clientAddress = requiredString(parameters, "clientAddress")
        require(clientAddress.matches(Regex("[0-9A-Fa-f:.]+/[0-9]{1,3}"))) {
            "Adresse cliente WireGuard invalide."
        }
        val allowedIps = stringList(parameters["allowedIps"])
        require(allowedIps.isNotEmpty() && allowedIps.all {
            it.matches(Regex("[0-9A-Fa-f:.]+/[0-9]{1,3}"))
        }) { "Routes WireGuard invalides." }
        val dns = stringList(parameters["dns"])
        require(dns.all { it.matches(Regex("[0-9A-Fa-f:.]+")) }) { "DNS WireGuard invalide." }
        val mtu = optionalInt(parameters["mtu"], 1280)
        require(mtu in 576..9000) { "MTU WireGuard invalide." }
        val keepalive = optionalInt(parameters["persistentKeepalive"], 25)
        require(keepalive in 0..65535) { "Keepalive WireGuard invalide." }
        val endpointHost = if (serverHost.contains(':')) "[$serverHost]" else serverHost

        return buildString {
            appendLine("[Interface]")
            appendLine("PrivateKey = $privateKey")
            appendLine("Address = $clientAddress")
            if (dns.isNotEmpty()) appendLine("DNS = ${dns.joinToString(", ")}")
            appendLine("MTU = $mtu")
            appendLine()
            appendLine("[Peer]")
            appendLine("PublicKey = $serverPublicKey")
            appendLine("Endpoint = $endpointHost:$serverPort")
            appendLine("AllowedIPs = ${allowedIps.joinToString(", ")}")
            append("PersistentKeepalive = $keepalive")
        }
    }

    private fun requiredString(parameters: Map<*, *>, key: String): String =
        (parameters[key] as? String)?.trim()?.takeIf { it.isNotEmpty() }
            ?: throw IllegalArgumentException("Configuration WireGuard incomplète: $key.")

    private fun requiredInt(parameters: Map<*, *>, key: String): Int =
        (parameters[key] as? Number)?.toInt()
            ?: (parameters[key] as? String)?.toIntOrNull()
            ?: throw IllegalArgumentException("Configuration WireGuard invalide: $key.")

    private fun optionalInt(value: Any?, default: Int): Int = when (value) {
        is Number -> value.toInt()
        is String -> value.toIntOrNull() ?: default
        else -> default
    }

    private fun stringList(value: Any?): List<String> =
        (value as? List<*>)?.mapNotNull { (it as? String)?.trim()?.takeIf(String::isNotEmpty) }
            ?: emptyList()
}
