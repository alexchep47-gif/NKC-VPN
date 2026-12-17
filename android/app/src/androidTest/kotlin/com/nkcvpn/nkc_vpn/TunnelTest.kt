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
    val timeout: Timeout = Timeout.seconds(240)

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
            assertEquals("204", fetchFromAnotherApp("http://connectivitycheck.gstatic.com/generate_204"))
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

    /** HTTP status seen by the shell user, a different app from NKC VPN. */
    private fun fetchFromAnotherApp(url: String): String =
        shell(
            "timeout 40 curl --silent --max-time 25 --output /dev/null --write-out %{http_code} $url",
            seconds = 60,
        ).trim()

    /**
     * Runs a shell command and returns its output. The read happens on another
     * thread with a deadline: a command that never closes its output must fail
     * the test with a clear message, not hang the whole job.
     */
    private fun shell(command: String, seconds: Long = 30): String {
        val output = instrumentation.uiAutomation.executeShellCommand(command)
        val stream = ParcelFileDescriptor.AutoCloseInputStream(output)
        val reader = Executors.newSingleThreadExecutor()
        try {
            val text = reader.submit<String> { stream.readBytes().decodeToString() }
            return text.get(seconds, TimeUnit.SECONDS)
        } catch (_: TimeoutException) {
            throw AssertionError("Shell command did not finish within $seconds s: ${command.substringBefore(' ')}")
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
