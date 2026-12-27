package com.notdev.vpn

import android.content.Context
import android.os.Build
import android.system.Os
import android.system.OsConstants
import java.io.File
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Aether endpoint scanner for Android, mirroring PattNG's AetherScanner and the
 * Windows host (xray/cmd/notdev-desktop/aether_scan_windows.go): spawn
 * libaether.so from nativeLibraryDir with --scan ironclad, stream verified
 * "candidate ok" hits, keep the final selected endpoint as fallback.
 */
object AetherScanner {
    data class Hit(
        val endpoint: String,
        val pingMs: Double = 0.0,
        val innerEndpoint: String? = null,
        val masqueSni: String? = null,
    ) {
        fun toMap(): Map<String, Any?> = mapOf(
            "endpoint" to endpoint,
            "pingMs" to pingMs,
            "innerEndpoint" to innerEndpoint,
            "masqueSni" to masqueSni,
        )
    }

    private val candidateLine = Regex("""(?:(?:wg|wireguard|masque)\s+)?candidate ok\s+(\S+)\s+rtt=(\S+)""")
    private val selectedMasqueLine = Regex("""selected MASQUE gateway (\S+)(?: \(rtt ([^ )]+)\))?""")
    private val selectedWgLine = Regex("""selected WireGuard endpoint (\S+)(?:.*?rtt ([^ )]+))?""")
    private val goolReadyLine = Regex("""gool ready: masque (\S+) carries wireguard (\S+)""")
    private val exitAcceptedLine = Regex("""exit location \S+ accepted""")
    private val exitRejectedLine = Regex("""exit location \S+ rejected""")
    private val masqueSniMoveLine =
        Regex("""the scan reached gateways only with the server name ([^\s;]+); switching to it""")

    private val executor = Executors.newSingleThreadExecutor()
    private val running = AtomicBoolean(false)
    @Volatile private var process: Process? = null
    @Volatile private var cancelled = false

    fun cancel() {
        cancelled = true
        process?.destroy()
    }

    fun pause() = signal(OsConstants.SIGSTOP)
    fun resume() = signal(OsConstants.SIGCONT)

    private fun signal(sig: Int) {
        val p = process ?: return
        try {
            // Process.pid() is not in the Android stub jar; use reflection.
            val pid = try {
                p.javaClass.getMethod("pid").invoke(p) as Long
            } catch (_: Exception) {
                val field = p.javaClass.getDeclaredField("pid")
                field.isAccessible = true
                field.getInt(p).toLong()
            }
            Os.kill(pid.toInt(), sig)
        } catch (_: Exception) {
        }
    }

    /** Runs the scan on a dedicated thread; [onResult] streams verified hits. */
    fun scan(
        context: Context,
        protocol: String,
        environment: Map<String, String>,
        outputCount: Int,
        timeoutSeconds: Int,
        onResult: (Hit) -> Unit,
        onDone: (List<Hit>?, String?) -> Unit,
    ) {
        if (!running.compareAndSet(false, true)) {
            onDone(null, "An Aether scan is already running.")
            return
        }
        cancelled = false
        executor.execute {
            try {
                val hits = runScan(context, protocol, environment, outputCount, timeoutSeconds, onResult)
                onDone(hits, null)
            } catch (e: Exception) {
                onDone(null, e.message ?: e.toString())
            } finally {
                process = null
                running.set(false)
            }
        }
    }

    private fun runScan(
        context: Context,
        protocol: String,
        settings: Map<String, String>,
        outputCount: Int,
        timeoutSeconds: Int,
        onResult: (Hit) -> Unit,
    ): List<Hit> {
        require(protocol in setOf("masque", "wg", "gool")) { "unsupported Aether scan protocol $protocol" }
        val binary = File(context.applicationInfo.nativeLibraryDir, "libaether.so")
        if (!binary.canExecute()) {
            throw IllegalStateException("Aether binary is not available for this device (arm64 only).")
        }
        val workDir = File(context.filesDir, "aether").apply { mkdirs() }
        val limit = if (outputCount in 1..3) outputCount else 3
        val needsExitAcceptance =
            !settings["AETHER_EXIT_LOC"].isNullOrBlank() || !settings["AETHER_HANDSHAKE_VIA"].isNullOrBlank()

        ensureIdentities(binary, workDir, settings, protocol)

        val args = buildArguments(protocol, settings)
        val log = File(workDir, "aether-scan.log")
        log.writeText("=== Aether endpoint scan started: protocol=$protocol args=${args.joinToString(" ")} ===\n")

        val builder = ProcessBuilder(listOf(binary.absolutePath) + args)
            .directory(workDir)
            .redirectErrorStream(true)
        builder.environment().apply {
            putAll(settings.filterKeys { it.startsWith("AETHER_") })
            put("HOME", workDir.absolutePath)
            put("TMPDIR", context.cacheDir.absolutePath)
            put("AETHER_CONFIG", File(workDir, "aether.toml").absolutePath)
            put("AETHER_MASQUE_CONFIG", File(workDir, "aether-masque.toml").absolutePath)
            put("AETHER_WG_CONFIG", File(workDir, "aether-wg.toml").absolutePath)
            put("AETHER_PROTOCOL", if (protocol == "gool") "masque" else protocol)
            put("AETHER_SCAN", settings["AETHER_SCAN"]?.trim().orEmpty().ifEmpty { "ironclad" })
            put("NO_COLOR", "1")
            put("LD_LIBRARY_PATH", context.applicationInfo.nativeLibraryDir)
        }
        val proc = builder.start()
        process = proc

        val results = mutableListOf<Hit>()
        val resultsLock = Any()
        @Volatile var readerError: Exception? = null
        val candidateRtts = mutableMapOf<String, Double>()
        var masqueSni = settings["AETHER_MASQUE_SNI"]?.trim().orEmpty()
        var selected: Hit? = null
        var pendingExitHit: Hit? = null

        fun appendHit(hit: Hit, final: Boolean) {
            if (hit.endpoint.isEmpty()) return
            val existing = results.indexOfFirst {
                it.endpoint == hit.endpoint && it.innerEndpoint == hit.innerEndpoint
            }
            if (existing >= 0) {
                val cur = results[existing]
                val updated = cur.copy(
                    pingMs = if (hit.pingMs > 0 && (cur.pingMs <= 0 || hit.pingMs < cur.pingMs)) hit.pingMs else cur.pingMs,
                    masqueSni = hit.masqueSni ?: cur.masqueSni,
                )
                results[existing] = updated
                sortHits(results)
                if (final || updated != cur) onResult(updated)
                return
            }
            results.add(hit)
            sortHits(results)
            while (results.size > limit) {
                val finalIndex = if (final) results.indexOfFirst {
                    it.endpoint == hit.endpoint && it.innerEndpoint == hit.innerEndpoint
                } else -1
                val evict = if (finalIndex == results.lastIndex) results.lastIndex - 1 else results.lastIndex
                results.removeAt(evict)
            }
            results.firstOrNull {
                it.endpoint == hit.endpoint && it.innerEndpoint == hit.innerEndpoint
            }?.let(onResult)
        }

        fun acceptLine(line: String) {
            candidateLine.find(line)?.let { m ->
                val endpoint = normalizeEndpoint(m.groupValues[1])
                val ping = parseRttMs(m.groupValues[2]) ?: return
                candidateRtts[endpoint] = ping
                if (protocol != "gool" && !needsExitAcceptance) {
                    appendHit(Hit(endpoint, ping, masqueSni = masqueSni.ifEmpty { null }), final = false)
                }
                return
            }
            masqueSniMoveLine.find(line)?.let {
                masqueSni = it.groupValues[1].trim()
                return
            }
            if (selected != null) return
            pendingExitHit?.let { pending ->
                if (exitAcceptedLine.containsMatchIn(line)) {
                    val hit = pending.copy(
                        pingMs = if (pending.pingMs <= 0) candidateRtts[pending.endpoint] ?: 0.0 else pending.pingMs,
                        masqueSni = masqueSni.ifEmpty { null },
                    )
                    selected = hit
                    pendingExitHit = null
                    appendHit(hit, final = true)
                } else if (exitRejectedLine.containsMatchIn(line)) {
                    pendingExitHit = null
                }
                return
            }
            val hit = parseSelected(protocol, line) ?: return
            val completed = hit.copy(
                pingMs = if (hit.pingMs <= 0) candidateRtts[hit.endpoint] ?: 0.0 else hit.pingMs,
                masqueSni = masqueSni.ifEmpty { null },
            )
            if (needsExitAcceptance) {
                pendingExitHit = completed
            } else {
                selected = completed
                appendHit(completed, final = true)
            }
        }

        val deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(
            timeoutSeconds.coerceIn(10, 480).toLong()
        )
        val readerThread = Thread {
            try {
                proc.inputStream.bufferedReader().useLines { lines ->
                    for (line in lines) {
                        try { log.appendText(line + "\n") } catch (_: Exception) {}
                        try { acceptLine(line) } catch (_: Exception) {}
                        if (selected != null) proc.destroy()
                    }
                }
            } catch (e: Exception) {
                readerError = e
            }
        }
        readerThread.isDaemon = true
        readerThread.start()

        while (proc.isAlive && !cancelled && System.nanoTime() < deadline) {
            Thread.sleep(200)
        }
        if (proc.isAlive) proc.destroy()
        proc.waitFor(5, TimeUnit.SECONDS)
        if (proc.isAlive) proc.destroyForcibly()
        readerThread.join(3000)
        if (readerThread.isAlive) {
            try { proc.inputStream.close() } catch (_: Exception) {}
            readerThread.join(1000)
        }
        val snapshot = synchronized(resultsLock) { sortHits(results); results.toList() }
        if (snapshot.isNotEmpty()) return snapshot
        throw IllegalStateException(
            if (cancelled) "Aether scan cancelled."
            else readerError?.message ?: "Aether did not select a verified $protocol endpoint; log: ${logTail(log)}"
        )
    }

    private fun sortHits(hits: MutableList<Hit>) {
        hits.sortWith(compareBy { if (it.pingMs <= 0) Double.MAX_VALUE else it.pingMs })
    }

    private fun parseSelected(protocol: String, line: String): Hit? {
        val match = when (protocol) {
            "masque" -> selectedMasqueLine.find(line)
            "wg" -> selectedWgLine.find(line)
            "gool" -> goolReadyLine.find(line)
            else -> null
        } ?: return null
        val endpoint = normalizeEndpoint(match.groupValues[1])
        if (endpoint.isEmpty()) return null
        return if (protocol == "gool") {
            Hit(endpoint, innerEndpoint = normalizeEndpoint(match.groupValues[2]))
        } else {
            Hit(endpoint, pingMs = parseRttMs(match.groupValues[2]) ?: 0.0)
        }
    }

    private fun parseRttMs(value: String): Double? {
        val v = value.trim()
        val (number, multiplier) = when {
            v.endsWith("ms") -> v.dropLast(2) to 1.0
            v.endsWith("µs") || v.endsWith("μs") || v.endsWith("us") -> v.dropLast(2) to 0.001
            v.endsWith("s") -> v.dropLast(1) to 1000.0
            else -> return null
        }
        return number.trim().toDoubleOrNull()?.times(multiplier)?.takeIf { it.isFinite() }
    }

    private fun normalizeEndpoint(value: String): String {
        if (value.count { it == ':' } > 1 && !value.startsWith("[")) {
            val last = value.lastIndexOf(':')
            return "[${value.substring(0, last)}]${value.substring(last)}"
        }
        return value
    }

    private fun logTail(log: File): String = try {
        log.readLines().takeLast(5).joinToString(" | ")
    } catch (_: Exception) {
        ""
    }

    /** Pre-register WARP identities like the Windows host (AETHER_REGISTER). */
    internal fun ensureIdentities(binary: File, workDir: File, settings: Map<String, String>, protocol: String) {
        val identities = when (protocol) {
            "wg" -> listOf("wg" to "aether-wg.toml")
            "gool" -> listOf("masque" to "aether-masque.toml", "wg" to "aether-wg.toml")
            else -> listOf("masque" to "aether-masque.toml")
        }
        for ((name, fileName) in identities) {
            val file = File(workDir, fileName)
            if (file.exists() && file.length() > 0) continue
            val builder = ProcessBuilder(binary.absolutePath)
                .directory(workDir)
                .redirectErrorStream(true)
            builder.environment().apply {
                putAll(settings.filterKeys { it.startsWith("AETHER_") })
                put("HOME", workDir.absolutePath)
                put("AETHER_CONFIG", File(workDir, "aether.toml").absolutePath)
                put("AETHER_MASQUE_CONFIG", File(workDir, "aether-masque.toml").absolutePath)
                put("AETHER_WG_CONFIG", File(workDir, "aether-wg.toml").absolutePath)
                put("AETHER_REGISTER", name)
                put("LD_LIBRARY_PATH", binary.parentFile?.absolutePath ?: "")
            }
            val proc = builder.start()
            val output = proc.inputStream.bufferedReader().readText()
            if (!proc.waitFor(120, TimeUnit.SECONDS)) {
                proc.destroyForcibly()
                throw IllegalStateException("register Aether $name identity timed out")
            }
            if (!file.exists() || file.length() == 0L) {
                throw IllegalStateException("register Aether $name identity failed: ${output.takeLast(300)}")
            }
        }
    }

    /** Identity file presence in filesDir/aether (masque/wg). */
    fun identityExists(context: Context, name: String): Boolean {
        val file = File(File(context.filesDir, "aether"), "aether-$name.toml")
        return file.exists() && file.length() > 0
    }

    /** Register identity if missing. Blocking. */
    fun provisionIdentity(context: Context, name: String) {
        val binary = File(context.applicationInfo.nativeLibraryDir, "libaether.so")
        if (!binary.canExecute()) {
            throw IllegalStateException("Aether binary is not available for this device (arm64 only).")
        }
        val workDir = File(context.filesDir, "aether").apply { mkdirs() }
        ensureIdentities(binary, workDir, emptyMap(), if (name == "wg") "wg" else "masque")
    }

    /** Force re-register one identity (delete + ensureIdentities). Blocking. */
    fun renewIdentity(context: Context, name: String) {
        val binary = File(context.applicationInfo.nativeLibraryDir, "libaether.so")
        if (!binary.canExecute()) {
            throw IllegalStateException("Aether binary is not available for this device (arm64 only).")
        }
        val workDir = File(context.filesDir, "aether").apply { mkdirs() }
        File(workDir, "aether-$name.toml").delete()
        ensureIdentities(binary, workDir, emptyMap(), if (name == "wg") "wg" else "masque")
    }

    /** Mirrors PattNG AetherArguments.Build(scan=true) / Windows aetherScanArguments. */
    private fun buildArguments(protocol: String, settings: Map<String, String>): List<String> {
        val args = mutableListOf(
            "--protocol", protocol,
            "--scan", settings["AETHER_SCAN"]?.trim().orEmpty().ifEmpty { "ironclad" },
            "--bind", "127.0.0.1:0",
            "--log-level", "info",
            "--no-quick-reconnect",
        )
        fun add(flag: String, key: String) {
            val value = settings[key]?.trim().orEmpty()
            if (value.isEmpty()) return
            if (value == "auto" && flag in setOf("--noize", "--opener", "--nat64")) return
            args += listOf(flag, value)
        }
        add("--ip", "AETHER_IP")
        add("--dns", "AETHER_DNS")
        if ((protocol != "masque" && protocol != "gool") || settings["AETHER_MASQUE_HTTP2"] != "1") {
            add("--noize", "AETHER_NOIZE")
        }
        add("--exit-loc", "AETHER_EXIT_LOC")
        add("--handshake-via", "AETHER_HANDSHAKE_VIA")
        if (protocol == "masque" || protocol == "gool") {
            add("--masque-sni", "AETHER_MASQUE_SNI")
            if (settings["AETHER_MASQUE_HTTP2"] == "1") {
                args += "--h2"
                if (settings["AETHER_MASQUE_H2_FRAGMENT"] == "1") {
                    args += "--fragment"
                    add("--fragment-size", "AETHER_MASQUE_H2_FRAGMENT_SIZE")
                    add("--fragment-delay", "AETHER_MASQUE_H2_FRAGMENT_DELAY")
                }
            } else {
                add("--opener", "AETHER_OPENER")
            }
            add("--ech", "AETHER_ECH")
            add("--ech-dns", "AETHER_ECH_DNS")
            add("--ech-domain", "AETHER_ECH_DOMAIN")
        }
        if (protocol == "gool") {
            add("--nat64", "AETHER_NAT64")
            add("--gool-peer", "AETHER_GOOL_INNER")
        }
        if (protocol == "wg") {
            add("--keepalive", "AETHER_WG_KEEPALIVE")
            if (settings["AETHER_WG_NO_PROFILE_RETRY"] == "1") args += "--no-profile-retry"
        }
        args += tlsFingerprintArguments(settings["AETHER_TLS_FINGERPRINT"])
        return args
    }

    /** PattNG AetherFingerprint.arguments (same table as the Windows host). */
    internal fun tlsFingerprintArguments(profile: String?): List<String> =
        when (profile?.trim()?.lowercase()) {
            "chrome-120" -> listOf(
                "--tls-ciphers", "ALL:!aPSK:!ECDSA+SHA1:!3DES",
                "--tls-groups", "X25519:P-256:P-384",
                "--tls-sigalgs", "ecdsa_secp256r1_sha256:rsa_pss_rsae_sha256:rsa_pkcs1_sha256:ecdsa_secp384r1_sha384:rsa_pss_rsae_sha384:rsa_pkcs1_sha384:rsa_pss_rsae_sha512:rsa_pkcs1_sha512",
                "--tls-cert-compression", "brotli",
                "--tls-alps", "old",
                "--enable-ech-grease",
            )
            "firefox" -> listOf(
                "--tls-ciphers", "ECDHE-ECDSA-AES128-GCM-SHA256:ECDHE-RSA-AES128-GCM-SHA256:ECDHE-ECDSA-CHACHA20-POLY1305:ECDHE-RSA-CHACHA20-POLY1305:ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-RSA-AES256-GCM-SHA384:ECDHE-RSA-AES128-SHA:ECDHE-RSA-AES256-SHA:AES128-GCM-SHA256:AES256-GCM-SHA384:AES128-SHA:AES256-SHA",
                "--tls13-ciphers", "TLS_AES_128_GCM_SHA256:TLS_CHACHA20_POLY1305_SHA256:TLS_AES_256_GCM_SHA384",
                "--tls-groups", "X25519MLKEM768:X25519:P-256:P-384:P-521",
                "--tls-key-shares", "X25519MLKEM768:X25519:P-256",
                "--tls-sigalgs", "ecdsa_secp256r1_sha256:ecdsa_secp384r1_sha384:ecdsa_secp521r1_sha512:rsa_pss_rsae_sha256:ecdsa_secp256r1_sha256:ed25519:rsa_pss_rsae_sha384:rsa_pss_rsae_sha512:rsa_pkcs1_sha256:rsa_pkcs1_sha384:rsa_pkcs1_sha512:ecdsa_sha1:rsa_pkcs1_sha1",
                "--tls-cert-compression", "zlib:brotli:zstd",
                "--disable-session-ticket",
                "--disable-extension-permutation",
                "--disable-grease",
                "--enable-ech-grease",
            )
            "semi-python" -> listOf(
                "--tls-ciphers", "ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-RSA-AES256-GCM-SHA384:ECDHE-ECDSA-AES128-GCM-SHA256:ECDHE-RSA-AES128-GCM-SHA256:ECDHE-ECDSA-CHACHA20-POLY1305:ECDHE-RSA-CHACHA20-POLY1305:ECDHE-ECDSA-AES256-SHA:ECDHE-RSA-AES256-SHA:ECDHE-ECDSA-AES128-SHA256:ECDHE-RSA-AES128-SHA256",
                "--tls13-ciphers", "TLS_AES_256_GCM_SHA384:TLS_CHACHA20_POLY1305_SHA256:TLS_AES_128_GCM_SHA256",
                "--tls-groups", "X25519MLKEM768:X25519:P-256:P-384:P-521",
                "--tls-sigalgs", "mldsa65:mldsa87:mldsa44:ecdsa_secp256r1_sha256:ecdsa_secp384r1_sha384:ecdsa_secp521r1_sha512:ed25519:rsa_pss_rsae_sha256:rsa_pss_rsae_sha384:rsa_pss_rsae_sha512:rsa_pkcs1_sha256:rsa_pkcs1_sha384:rsa_pkcs1_sha512",
                "--disable-grease",
                "--disable-ocsp-stapling",
                "--disable-sct",
                "--disable-extension-permutation",
            )
            "go" -> listOf(
                "--tls-ciphers", "ECDHE-ECDSA-AES128-GCM-SHA256:ECDHE-RSA-AES128-GCM-SHA256:ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-RSA-AES256-GCM-SHA384:ECDHE-ECDSA-CHACHA20-POLY1305:ECDHE-RSA-CHACHA20-POLY1305:ECDHE-ECDSA-AES128-SHA:ECDHE-RSA-AES128-SHA:ECDHE-ECDSA-AES256-SHA:ECDHE-RSA-AES256-SHA",
                "--tls-groups", "X25519MLKEM768:X25519:P-256:P-384:P-521",
                "--tls-sigalgs", "mldsa44:mldsa65:mldsa87:rsa_pss_rsae_sha256:ecdsa_secp256r1_sha256:ed25519:rsa_pss_rsae_sha384:rsa_pss_rsae_sha512:rsa_pkcs1_sha256:rsa_pkcs1_sha384:rsa_pkcs1_sha512",
                "--disable-grease",
                "--disable-session-ticket",
                "--disable-extension-permutation",
            )
            else -> listOf(
                "--tls-ciphers", "ALL:!aPSK:!ECDSA+SHA1:!3DES",
                "--tls-groups", "X25519MLKEM768:X25519:P-256:P-384",
                "--tls-sigalgs", "mldsa44:mldsa65:mldsa87:ecdsa_secp256r1_sha256:rsa_pss_rsae_sha256:rsa_pkcs1_sha256:ecdsa_secp384r1_sha384:rsa_pss_rsae_sha384:rsa_pkcs1_sha384:rsa_pss_rsae_sha512:rsa_pkcs1_sha512",
                "--tls-cert-compression", "brotli",
                "--tls-alps", "new",
                "--tls-trust-anchors", "44947.2.1:44947.2.6:44947.2.13:44947.2.14:44947.2.15:44947.2.18:44947.2.19:44947.2.20:52580.200109.1.7:52580.200109.1.8:52580.200109.1.9:52580.200109.1.10:52580.200109.1.11:52580.200109.1.12:52580.200109.1.13:52580.200109.1.18:52580.200109.1.19:11129.9.1:11129.9.4:11129.9.5:11129.9.6:11129.9.7:11129.9.8:11129.9.10:11129.9.11:11129.9.12:11129.9.13:11129.9.15",
                "--tls-server-padding", "6000",
                "--enable-grease-sigalgs",
                "--enable-ech-grease",
            )
        }
}
