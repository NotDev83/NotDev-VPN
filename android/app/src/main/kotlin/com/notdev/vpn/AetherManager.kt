package com.notdev.vpn

import android.content.Context
import android.util.Log
import java.io.File
import java.net.InetSocketAddress
import java.net.Socket
import java.util.concurrent.TimeUnit

/**
 * Aether connection on Android, mirroring PattNG / the Windows host
 * (xray/cmd/notdev-desktop/aether_windows.go): spawn libaether.so from
 * nativeLibraryDir as a subprocess. It binds its SOCKS5 listener on
 * 127.0.0.1:1819 (Xray's "proxy"/"aether-base" outbound points there) and
 * dials its own control plane through Xray's direct bootstrap inbound
 * (--upstream socks5://127.0.0.1:10833), so Aether traffic itself never
 * loops into the tunnel. The app is disallowed from the TUN, so the
 * subprocess sockets go direct (the PattNG protect() equivalent here).
 * All MASQUE/WARP settings arrive as AETHER_* environment variables built
 * in Dart (buildAetherEnvironment) - same mapping as Windows.
 */
object AetherManager {
    private const val TAG = "NotDevAether"
    const val SOCKS_PORT = 1819
    const val UPSTREAM_PORT = 10833

    @Volatile private var process: Process? = null
    @Volatile private var reader: Thread? = null
    var onExit: ((String) -> Unit)? = null

    val isRunning: Boolean get() = process?.isAlive == true

    /**
     * Starts Aether and blocks until its SOCKS listener accepts connections
     * (scan + tunnel establishment can take a while). Xray must already be
     * running so the upstream inbound exists. Throws with the log tail on
     * failure. [shouldStop] is polled so Disconnect cancels the wait.
     */
    fun start(
        context: Context,
        protocol: String,
        settings: Map<String, String>,
        shouldStop: () -> Boolean,
    ) {
        require(protocol in setOf("masque", "wg", "gool")) { "unsupported Aether protocol $protocol" }
        stop()
        val binary = File(context.applicationInfo.nativeLibraryDir, "libaether.so")
        if (!binary.canExecute()) {
            throw IllegalStateException("Aether binary is not available for this device (arm64 only).")
        }
        if (portOpen(SOCKS_PORT)) {
            throw IllegalStateException("Aether SOCKS port $SOCKS_PORT is already in use")
        }
        val workDir = File(context.filesDir, "aether").apply { mkdirs() }
        AetherScanner.ensureIdentities(binary, workDir, settings, protocol)

        val scanMode = settings["AETHER_SCAN"]?.trim().orEmpty().ifEmpty { "balanced" }
        val protocolFlag = when (protocol) {
            "wg" -> "--wg"
            "gool" -> "--gool"
            else -> "--masque"
        }
        val peer = (if (protocol == "wg") settings["AETHER_WG_PEER"] else settings["AETHER_PEER"])
            ?.trim().orEmpty()
        val args = mutableListOf(binary.absolutePath, protocolFlag)
        if (peer.isNotEmpty()) {
            // Manual/scanned endpoint: force it and skip scanning, otherwise
            // --scan reselects its own gateway and ignores the endpoint.
            args += listOf(if (protocol == "wg") "--wg-peer" else "--peer", peer)
            if (protocol != "wg" && settings["AETHER_MASQUE_HTTP2"] == "1") {
                args += listOf("--h2-peer", peer)
            }
        } else {
            args += listOf("--scan", scanMode)
        }
        args += listOf(
            "--bind", "127.0.0.1:$SOCKS_PORT",
            "--upstream", "socks5://127.0.0.1:$UPSTREAM_PORT",
            "--stats",
        )
        args += AetherScanner.tlsFingerprintArguments(settings["AETHER_TLS_FINGERPRINT"])

        val log = File(workDir, "aether.log")
        log.appendText("=== Aether connect started: protocol=$protocol scan=$scanMode peer=${peer.ifEmpty { "scan" }} ===\n")
        val builder = ProcessBuilder(args).directory(workDir).redirectErrorStream(true)
        builder.environment().apply {
            // Same whitelist as the Windows host's aetherEnvironment.
            putAll(settings.filterKeys { it in ALLOWED_ENV })
            put("HOME", workDir.absolutePath)
            put("TMPDIR", context.cacheDir.absolutePath)
            put("AETHER_CONFIG", File(workDir, "aether.toml").absolutePath)
            put("AETHER_MASQUE_CONFIG", File(workDir, "aether-masque.toml").absolutePath)
            put("AETHER_WG_CONFIG", File(workDir, "aether-wg.toml").absolutePath)
            put("AETHER_LOG_LEVEL", "info")
            put("AETHER_PROTOCOL", protocol)
            put("NO_COLOR", "1")
            put("LD_LIBRARY_PATH", context.applicationInfo.nativeLibraryDir)
        }
        val proc = builder.start()
        process = proc
        CoreManager.setDetail(
            if (protocol == "gool") "Aether · Connecting via GOOL…" else "Aether · Connecting to WARP…"
        )
        val thread = Thread {
            try {
                proc.inputStream.bufferedReader().forEachLine { line ->
                    log.appendText(line + "\n")
                    detailFrom(line)?.let { CoreManager.setDetail(it) }
                }
            } catch (_: Exception) {
            }
            if (process === proc) {
                process = null
                if (!shouldStop()) {
                    onExit?.invoke("Aether stopped: ${logTail(log)}")
                }
            }
        }
        thread.isDaemon = true
        reader = thread
        thread.start()

        val deadline = System.nanoTime() + TimeUnit.MINUTES.toNanos(15)
        while (System.nanoTime() < deadline) {
            if (shouldStop()) {
                stop()
                throw IllegalStateException("Aether connection cancelled")
            }
            if (!proc.isAlive) {
                process = null
                throw IllegalStateException("Aether exited before ready; log: ${logTail(log)}")
            }
            if (portOpen(SOCKS_PORT)) {
                Log.i(TAG, "Aether SOCKS ready on $SOCKS_PORT")
                CoreManager.setDetail("Aether · Connected")
                return
            }
            Thread.sleep(250)
        }
        stop()
        throw IllegalStateException("Aether did not establish its tunnel within 15 minutes; log: ${logTail(log)}")
    }

    fun stop() {
        val proc = process ?: return
        process = null
        try {
            proc.destroy()
            if (!proc.waitFor(3, TimeUnit.SECONDS)) proc.destroyForcibly()
        } catch (_: Exception) {
        }
    }

    private fun detailFrom(line: String): String? = when {
        line.contains("selected MASQUE gateway") -> "Aether · MASQUE gateway selected…"
        line.contains("selected WireGuard endpoint") -> "Aether · WireGuard endpoint selected…"
        line.contains("gool ready") -> "Aether · GOOL ready…"
        line.contains("candidate ok") -> "Aether · Scanning endpoints…"
        else -> null
    }

    private fun portOpen(port: Int): Boolean = try {
        Socket().use { it.connect(InetSocketAddress("127.0.0.1", port), 350) }
        true
    } catch (_: Exception) {
        false
    }

    private fun logTail(log: File): String = try {
        log.readLines().takeLast(5).joinToString(" | ")
    } catch (_: Exception) {
        ""
    }

    private val ALLOWED_ENV = setOf(
        "AETHER_SCAN", "AETHER_IP", "AETHER_NOIZE", "AETHER_DNS",
        "AETHER_EXIT_LOC", "AETHER_HANDSHAKE_VIA", "AETHER_PEER",
        "AETHER_MASQUE_HTTP2", "AETHER_MASQUE_SNI",
        "AETHER_ECH", "AETHER_ECH_DNS", "AETHER_ECH_DOMAIN",
        "AETHER_MASQUE_H2_FRAGMENT", "AETHER_MASQUE_H2_FRAGMENT_SIZE",
        "AETHER_MASQUE_H2_FRAGMENT_DELAY",
        "AETHER_WG_KEEPALIVE", "AETHER_WG_NO_PROFILE_RETRY", "AETHER_WG_PEER",
        "AETHER_NAT64", "AETHER_GOOL_INNER", "AETHER_OPENER",
        "AETHER_TLS_FINGERPRINT",
    )
}
