package com.nkcvpn.nkc_vpn

import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.VpnService
import android.os.ParcelFileDescriptor
import android.util.Base64
import android.util.Log
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.Timeout
import org.junit.runner.RunWith
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.TimeoutException

/**
 * Opens the real tunnel of the app on a real Android system, towards a real Xray
 * server started by tool/android_tunnel_test.sh with an account created by the API.
 */
@RunWith(AndroidJUnit4::class)
class TunnelTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context = instrumentation.targetContext
    private val profile: JSONObject = JSONObject(
        String(
            Base64.decode(
                InstrumentationRegistry.getArguments().getString("profile"),
                Base64.URL_SAFE,
            )
        )
    )

    /** A stuck step fails the test with its stack instead of hanging the job. */
    @get:Rule
    val timeout: Timeout = Timeout.seconds(420)

    @Before
    fun allowVpn() {
        // Stands for the customer accepting Android's VPN dialog.
        shell("appops set ${context.packageName} ACTIVATE_VPN allow")
        assertNull("Android still asks for the VPN consent", VpnService.prepare(context))
    }

    @After
    fun disconnect() {
        NkcVpnService.stop(context)
        waitFor(15) { NkcVpnService.currentState == "disconnected" }
    }

    @Test
    fun wholePhoneUsesTheTunnelAndCanReconnect() {
        repeat(2) { attempt ->
            connect(profile)
            assertEquals("attempt $attempt: ${NkcVpnService.lastErrorDetail}", "connected", NkcVpnService.currentState)
            assertTrue("The VPN is not the active network", vpnIsActive())
            // Another application (the shell) must reach the Internet too, DNS included.
            Log.i("TestRunner", "attempt $attempt: fetching from another app")
            probeNetwork(attempt)
            // Right after a reconnection Android may take some seconds to send other
            // apps' DNS into the new VPN network: the delay is logged, not hidden.
            val since = System.currentTimeMillis()
            var status = ""
            var tries = 0
            while (tries < 3 && !(status.startsWith("HTTP/") && " 204" in status)) {
                status = fetchFromAnotherApp("connectivitycheck.gstatic.com")
                tries++
            }
            Log.i("TestRunner", "attempt $attempt: another app was through after ${System.currentTimeMillis() - since} ms")
            if (!(status.startsWith("HTTP/") && " 204" in status)) diagnose()
            assertTrue("attempt $attempt: another app got '$status'", status.startsWith("HTTP/") && " 204" in status)
            Log.i("TestRunner", "attempt $attempt: stopping the tunnel")
            NkcVpnService.stop(context)
            assertTrue("The tunnel did not stop", waitFor(15) { NkcVpnService.currentState == "disconnected" })
            assertTrue("The VPN network survived", waitFor(15) { !vpnIsActive() })
        }
    }

    @Test
    fun unknownAccountIsNeverShownAsConnected() {
        val stranger = JSONObject(profile.toString()).put("uuid", "00000000-0000-4000-8000-000000000000")
        connect(stranger)
        assertEquals("error", NkcVpnService.currentState)
        assertTrue(
            "Unclear message: ${NkcVpnService.lastErrorDetail}",
            NkcVpnService.lastErrorDetail.orEmpty().contains("refuse ce compte"),
        )
        assertTrue("A VPN was left open", !vpnIsActive())
    }

    private fun connect(target: JSONObject) {
        NkcVpnService.start(context, target.toString())
        waitFor(90) { NkcVpnService.currentState == "connected" || NkcVpnService.currentState == "error" }
    }

    private fun vpnIsActive(): Boolean {
        val manager = context.getSystemService(ConnectivityManager::class.java)
        return manager.getNetworkCapabilities(manager.activeNetwork)
            ?.hasTransport(NetworkCapabilities.TRANSPORT_VPN) == true
    }

    /**
     * HTTP status line seen by the shell user, a different app from NKC VPN:
     * DNS and a TCP connection made outside the app must cross the tunnel too.
     * Uses toybox `nc`, present on every Android build (curl is not).
     */
    private fun fetchFromAnotherApp(host: String): String {
        val (out, err) = shellScript(
            """
            printf 'GET /generate_204 HTTP/1.0\r\nHost: $host\r\nConnection: close\r\n\r\n' | timeout 30 nc $host 80 | head -n 1
            """.trimIndent(),
            seconds = 60,
        )
        Log.i("TestRunner", "another app saw: ${out.trim()} ${err.trim()}".take(300))
        return out.trim()
    }

    /** Times, as the shell user sees them, a TCP connection to an address and a DNS lookup. */
    private fun probeNetwork(attempt: Int) {
        val (out, err) = shellScript(
            """
            echo "t0 ${'$'}(date +%T.%N)"
            echo "ip: ${'$'}(printf 'GET / HTTP/1.0\r\nHost: 1.1.1.1\r\n\r\n' | timeout 10 nc 1.1.1.1 80 | head -n 1) at ${'$'}(date +%T.%N)"
            echo "dns: ${'$'}(timeout 10 ping -c 1 -W 5 connectivitycheck.gstatic.com 2>&1 | head -n 1) at ${'$'}(date +%T.%N)"
            ip link 2>&1 | grep -E 'tun' | head -n 5
            """.trimIndent(),
            seconds = 40,
        )
        (out + "\n" + err).lines().filter { it.isNotBlank() }
            .forEach { Log.i("TestRunner", "attempt $attempt probe: ${it.take(300)}") }
    }

    /** What Android itself says about networks, routes and DNS while other apps are cut off. */
    private fun diagnose() {
        val (out, err) = shellScript(
            """
            echo "ip literal: ${'$'}(printf 'GET / HTTP/1.0\r\nHost: 1.1.1.1\r\n\r\n' | timeout 10 nc 1.1.1.1 80 | head -n 1)"
            echo "--- ip rule"; ip rule 2>&1 | head -n 60
            echo "--- routes"; ip route show table all 2>&1 | grep -E 'tun|default' | head -n 40
            echo "--- connectivity"; dumpsys connectivity 2>&1 | head -n 250
            echo "--- dnsresolver"; dumpsys dnsresolver 2>&1 | head -n 150
            """.trimIndent(),
            seconds = 60,
        )
        (out + "\n" + err).lines().filter { it.isNotBlank() }
            .forEach { Log.i("TestRunner", "diagnosis: ${it.take(400)}") }
    }

    private fun shell(command: String): String =
        read(ParcelFileDescriptor.AutoCloseInputStream(instrumentation.uiAutomation.executeShellCommand(command)), 30)

    /** Runs [script] with `sh` as the shell user; returns stdout and stderr, with a deadline. */
    private fun shellScript(script: String, seconds: Long): Pair<String, String> {
        val (stdout, stdin, stderr) = instrumentation.uiAutomation.executeShellCommandRwe("sh")
        ParcelFileDescriptor.AutoCloseOutputStream(stdin).use { it.write((script + "\nexit\n").toByteArray()) }
        val errors = Executors.newSingleThreadExecutor()
        val err = errors.submit<String> { read(ParcelFileDescriptor.AutoCloseInputStream(stderr), seconds) }
        val out = read(ParcelFileDescriptor.AutoCloseInputStream(stdout), seconds)
        return try {
            out to err.get(5, TimeUnit.SECONDS)
        } catch (_: TimeoutException) {
            out to ""
        } finally {
            errors.shutdownNow()
        }
    }

    /**
     * Reads a stream to its end on another thread: a command that never closes
     * its output must fail the test with a clear message, not hang the job.
     */
    private fun read(stream: java.io.InputStream, seconds: Long): String {
        val reader = Executors.newSingleThreadExecutor()
        try {
            return reader.submit<String> { stream.readBytes().decodeToString() }.get(seconds, TimeUnit.SECONDS)
        } catch (_: TimeoutException) {
            throw AssertionError("Shell command did not finish within $seconds s")
        } finally {
            stream.close()
            reader.shutdownNow()
        }
    }

    private fun waitFor(seconds: Int, condition: () -> Boolean): Boolean {
        repeat(seconds * 5) {
            if (condition()) return true
            Thread.sleep(200)
        }
        return condition()
    }
}
