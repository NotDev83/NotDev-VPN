package com.notdev.vpn

import android.content.Context
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.InetSocketAddress
import java.net.ServerSocket
import java.net.Socket
import java.net.URL
import java.util.concurrent.TimeUnit

/**
 * Firefox VPN core on Android, mirroring the Windows host
 * (xray/cmd/notdev-desktop/firefox_windows.go): spawn libfirefoxcore.so
 * with `-app -data-dir <filesDir/firefox>`, read the local API token file,
 * configure proxy listen 127.0.0.1:10810 (Xray's firefox outbound), and
 * drive sign-in/accounts/locations/settings/power through the loopback
 * dashboard API. The token never leaves native code.
 */
object FirefoxManager {
    private const val TAG = "NotDevFirefox"
    const val PROXY_PORT = 10810
    private const val DEFAULT_DASHBOARD_PORT = 11820
    private const val DASHBOARD_PORT_FILE = "dashboard-port"
    private const val TOKEN_FILE = "local-api.token"

    @Volatile private var process: Process? = null
    @Volatile private var activeDashboardPort = DEFAULT_DASHBOARD_PORT
    @Volatile private var token: String = ""
    @Volatile private var configured = false
    private val lock = Any()

    val isRunning: Boolean get() = process?.isAlive == true && token.isNotEmpty()

    private fun dataDir(context: Context) = File(context.filesDir, "firefox").apply { mkdirs() }

    /** The dashboard port, persisted like Windows (dashboard-port file). */
    private fun dashboardPort(context: Context): Int {
        val saved = try {
            File(dataDir(context), DASHBOARD_PORT_FILE).readText().trim().toInt()
        } catch (_: Exception) {
            DEFAULT_DASHBOARD_PORT
        }
        return if (saved in 1024..65535) saved else DEFAULT_DASHBOARD_PORT
    }

    /** Starts the core if needed and waits for its local API. Blocking; call off-main. */
    fun ensureCore(context: Context) {
        activeDashboardPort = dashboardPort(context)
        synchronized(lock) {
            if (isRunning) return
            if (process?.isAlive == true) {
                waitReady(context)
                return
            }
            val binary = File(context.applicationInfo.nativeLibraryDir, "libfirefoxcore.so")
            if (!binary.canExecute()) {
                throw IllegalStateException("Firefox VPN core is not available for this device (arm64 only).")
            }
            val dir = dataDir(context)
            val log = File(dir, "firefox.log")
            val builder = ProcessBuilder(binary.absolutePath, "-app", "-data-dir", dir.absolutePath)
                .directory(dir)
                .redirectErrorStream(true)
            builder.environment().apply {
                put("HOME", dir.absolutePath)
                put("TMPDIR", context.cacheDir.absolutePath)
                put("NOTDEV_FIREFOX_DASHBOARD_LISTEN", "127.0.0.1:${dashboardPort(context)}")
                put("LD_LIBRARY_PATH", context.applicationInfo.nativeLibraryDir)
            }
            val proc = builder.start()
            process = proc
            token = ""
            configured = false
            Thread {
                try {
                    proc.inputStream.bufferedReader().forEachLine { log.appendText(it + "\n") }
                } catch (_: Exception) {
                }
                if (process === proc) {
                    process = null
                    token = ""
                    configured = false
                }
            }.apply { isDaemon = true }.start()
            waitReady(context)
            ensureSettings(context)
        }
    }

    private fun waitReady(context: Context) {
        val deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(25)
        val tokenFile = File(dataDir(context), TOKEN_FILE)
        while (System.nanoTime() < deadline) {
            val proc = process
            if (proc == null || !proc.isAlive) {
                throw IllegalStateException("Firefox VPN core exited during startup")
            }
            if (tokenFile.exists()) {
                val value = tokenFile.readText().trim()
                if (value.isNotEmpty()) {
                    token = value
                    try {
                        api("GET", "/api/status", null)
                        return
                    } catch (_: Exception) {
                    }
                }
            }
            Thread.sleep(150)
        }
        throw IllegalStateException("Firefox VPN core did not become ready within 25 seconds")
    }

    /** Same baseline config as Windows ensureFirefoxCoreSettings (once per process). */
    private fun ensureSettings(context: Context) {
        if (configured) return
        val view = JSONObject(api("GET", "/api/settings", null))
        val cfg = view.optJSONObject("config")
            ?: throw IllegalStateException("Firefox VPN core returned no settings config")
        val accountsView = JSONObject(api("GET", "/api/accounts", null))
        val accounts = accountsView.optJSONArray("accounts") ?: JSONArray()
        val sorted = (0 until accounts.length()).map { accounts.getJSONObject(it) }
            .sortedBy { it.optInt("position") }
        val order = JSONArray()
        sorted.forEach {
            order.put(JSONObject().put("id", it.optString("id")).put("enabled", it.optBoolean("enabled")))
        }
        val accountsCfg = cfg.optJSONObject("accounts") ?: JSONObject().also { cfg.put("accounts", it) }
        accountsCfg.put("order", order)
        val proxy = cfg.optJSONObject("proxy") ?: JSONObject().also { cfg.put("proxy", it) }
        proxy.put("listen", "127.0.0.1:$PROXY_PORT")
        proxy.put("username", "")
        proxy.put("password", "")
        if (proxy.optString("country").isBlank()) proxy.put("country", "fastest")
        val dashboard = cfg.optJSONObject("dashboard") ?: JSONObject().also { cfg.put("dashboard", it) }
        dashboard.put("enabled", true)
        dashboard.put("listen", "127.0.0.1:${dashboardPort(context)}")
        val systemProxy = cfg.optJSONObject("system_proxy") ?: JSONObject().also { cfg.put("system_proxy", it) }
        systemProxy.put("mode", "clear")
        val routing = cfg.optJSONObject("routing") ?: JSONObject().also { cfg.put("routing", it) }
        routing.put("enabled", false)
        val network = cfg.optJSONObject("network") ?: JSONObject().also { cfg.put("network", it) }
        network.put("shared_relay_enabled", false)
        network.put("upstream_proxy_enabled", false)
        network.put("upstream_proxy", "")
        network.put("upstream_proxy_username", "")
        network.put("upstream_proxy_password", "")
        api("PUT", "/api/settings", JSONObject().put("config", cfg).toString())
        configured = true
    }

    fun api(method: String, path: String, payload: String?): String {
        require(path.startsWith("/api/") && !path.contains("..")) { "invalid Firefox VPN API path" }
        if (token.isEmpty()) throw IllegalStateException("Firefox VPN local API is not ready")
        val timeout = if (path == "/api/locations/ping") 150_000 else 45_000
        val conn = URL("http://127.0.0.1:$activeDashboardPort$path").openConnection() as HttpURLConnection
        conn.requestMethod = method
        conn.connectTimeout = 10_000
        conn.readTimeout = timeout
        conn.instanceFollowRedirects = false
        conn.setRequestProperty("X-Local-Token", token)
        conn.setRequestProperty("Accept", "application/json")
        if (payload != null) {
            conn.doOutput = true
            conn.setRequestProperty("Content-Type", "application/json")
            conn.outputStream.use { it.write(payload.toByteArray()) }
        }
        val code = conn.responseCode
        val stream = if (code in 200..299) conn.inputStream else conn.errorStream
        val raw = stream?.bufferedReader()?.use { it.readText() } ?: ""
        if (code !in 200..299) {
            val detail = try {
                JSONObject(raw).optString("error")
            } catch (_: Exception) {
                ""
            }
            throw IllegalStateException("Firefox VPN: ${detail.ifEmpty { "HTTP $code" }}")
        }
        return raw
    }

    /** Dart firefoxCommand actions -> dashboard API, same mapping as Windows. Blocking. */
    fun command(context: Context, action: String, payloadJson: String?): String {
        if (action == "dashboardPort") {
            return JSONObject().put("port", dashboardPort(context)).toString()
        }
        if (action == "setDashboardPort") return setDashboardPort(context, payloadJson)
        ensureCore(context)
        val payload = if (payloadJson.isNullOrBlank()) JSONObject() else JSONObject(payloadJson)
        fun id(): String {
            val value = payload.optString("id")
            require(Regex("^[a-fA-F0-9]{12}$").matches(value)) { "invalid Firefox VPN account id" }
            return value
        }
        return when (action) {
            "status" -> api("GET", "/api/status", null)
            "locations" -> api("GET", "/api/locations", null)
            "locationPings" -> api("POST", "/api/locations/ping", "{\"fresh\":false}")
            "accounts" -> api("GET", "/api/accounts", null)
            "activateAccount" -> api("POST", "/api/accounts/${id()}/activate", "{}")
            "deleteAccount" -> api("DELETE", "/api/accounts/${id()}", null)
            "setAccountEnabled" -> api(
                "POST", "/api/accounts/${id()}/enabled",
                JSONObject().put("enabled", payload.optBoolean("enabled")).toString()
            )
            "refreshAccountQuota" -> api("POST", "/api/accounts/${id()}/refresh", "{}")
            "moveAccount" -> moveAccount(id(), payload.optInt("direction"))
            "settings" -> api("GET", "/api/settings", null)
            "saveSettings" -> saveSettings(payload)
            "setLocation" -> {
                val country = payload.optString("country")
                require(country.isNotEmpty()) { "a country code or fastest is required" }
                api("POST", "/api/location", JSONObject().put("country", country).toString())
            }
            "signInBrowser" -> api("POST", "/api/signin/browser", payload.toString())
            "signInBrowserProxyOpen" -> api("POST", "/api/signin/browser/proxy", payload.toString())
            "signInBrowserProxyClose" -> api("DELETE", "/api/signin/browser/proxy", null)
            "signInStart" -> api("POST", "/api/signin", payload.toString())
            "signInPoll", "signInAnswer", "signInCancel" -> {
                val session = payload.optString("id")
                require(Regex("^[a-fA-F0-9]{24}$").matches(session)) { "invalid Firefox VPN sign-in session" }
                when (action) {
                    "signInPoll" -> api("GET", "/api/signin/$session", null)
                    "signInAnswer" -> api(
                        "POST", "/api/signin/$session",
                        JSONObject().put("value", payload.optString("value")).toString()
                    )
                    else -> api("DELETE", "/api/signin/$session", null)
                }
            }
            "connect" -> {
                startProxy(context, upstream = "")
                api("GET", "/api/status", null)
            }
            "disconnect" -> {
                stopProxy()
                api("GET", "/api/status", null)
            }
            else -> throw IllegalArgumentException("unknown Firefox VPN action $action")
        }
    }

    /** Same contract as Windows: validate, check the port is free, stop the
     * core, persist; the core restarts lazily on the new port. */
    private fun setDashboardPort(context: Context, payloadJson: String?): String {
        val payload = if (payloadJson.isNullOrBlank()) JSONObject() else JSONObject(payloadJson)
        val port = payload.optInt("port", -1)
        require(port in 1024..65535) { "dashboard port must be between 1024 and 65535" }
        if (port == dashboardPort(context)) {
            return JSONObject().put("port", port).toString()
        }
        try {
            ServerSocket().use { it.bind(InetSocketAddress("127.0.0.1", port)) }
        } catch (e: Exception) {
            throw IllegalStateException("dashboard port $port is unavailable: ${e.message}")
        }
        stopCore()
        File(dataDir(context), DASHBOARD_PORT_FILE).writeText(port.toString())
        activeDashboardPort = port
        return JSONObject().put("port", port).toString()
    }

    private fun moveAccount(id: String, direction: Int): String {
        require(direction == -1 || direction == 1) { "invalid Firefox VPN account move" }
        val view = JSONObject(api("GET", "/api/accounts", null))
        val accounts = view.optJSONArray("accounts") ?: JSONArray()
        val sorted = (0 until accounts.length()).map { accounts.getJSONObject(it) }
            .sortedBy { it.optInt("position") }.toMutableList()
        val index = sorted.indexOfFirst { it.optString("id") == id }
        if (index < 0) throw IllegalStateException("Firefox VPN account was not found")
        val target = index + direction
        if (target !in sorted.indices) return view.toString()
        val tmp = sorted[index]; sorted[index] = sorted[target]; sorted[target] = tmp
        val ids = JSONArray()
        sorted.forEach { ids.put(it.optString("id")) }
        return api("POST", "/api/accounts/order", JSONObject().put("ids", ids).toString())
    }

    private fun saveSettings(payload: JSONObject): String {
        val view = JSONObject(api("GET", "/api/settings", null))
        val cfg = view.optJSONObject("config")
            ?: throw IllegalStateException("Firefox VPN core returned no settings config")
        val network = cfg.optJSONObject("network") ?: JSONObject().also { cfg.put("network", it) }
        var changed = false
        if (payload.has("apiRelay")) {
            var relay = payload.optString("apiRelay").trim()
            if (relay.isNotEmpty()) {
                val url = URL(relay)
                require(
                    url.protocol == "https" && url.host.endsWith(".workers.dev") &&
                        Regex("^/r/([a-f0-9]{16}|[a-f0-9]{64})$").matches(url.path)
                ) { "Firefox VPN Worker URL must be HTTPS and include its generated /r/<path> route" }
                relay = "https://${url.host}${url.path}"
            }
            network.put("api_relay", relay); changed = true
        }
        if (payload.has("apiRelaySecret")) {
            val secret = payload.optString("apiRelaySecret")
            require(secret.isEmpty() || secret.length >= 32) { "Worker secret must contain at least 32 characters" }
            network.put("api_relay_secret", secret); changed = true
        }
        if (payload.has("apiRelayEnabled")) {
            val enabled = payload.optBoolean("apiRelayEnabled")
            if (enabled) {
                require(
                    network.optString("api_relay").isNotBlank() &&
                        network.optString("api_relay_secret").trim().length >= 32
                ) { "Enter the Worker root URL and a secret of at least 32 characters before enabling the relay" }
            }
            network.put("api_relay_enabled", enabled); changed = true
        }
        network.put("shared_relay_enabled", false)
        if (payload.has("dnsServers")) {
            val servers = payload.optJSONArray("dnsServers") ?: JSONArray()
            for (i in 0 until servers.length()) {
                val server = servers.optString(i)
                require(server.isNotBlank() && server.length <= 512) {
                    "Firefox VPN DNS servers must be non-empty strings no longer than 512 characters"
                }
            }
            val dns = cfg.optJSONObject("dns") ?: JSONObject().also { cfg.put("dns", it) }
            dns.put("servers", servers); changed = true
        }
        if (payload.has("helloSplit")) {
            val mode = payload.optString("helloSplit")
            require(mode in setOf("off", "auto", "sni", "first-byte", "record")) { "invalid TLS fragment mode" }
            network.put("hello_split", mode); changed = true
        }
        if (payload.has("dnsFallback")) {
            val dns = cfg.optJSONObject("dns") ?: JSONObject().also { cfg.put("dns", it) }
            dns.put("fallback_to_system", payload.optBoolean("dnsFallback")); changed = true
        }
        if (changed) api("PUT", "/api/settings", JSONObject().put("config", cfg).toString())
        return api("GET", "/api/settings", null)
    }

    /** Power on and wait for SOCKS 10810. [upstream] = socks5 address or "" (direct). */
    fun startProxy(context: Context, upstream: String) {
        ensureCore(context)
        setUpstreamProxy(upstream)
        val accounts = JSONObject(api("GET", "/api/accounts", null)).optJSONArray("accounts") ?: JSONArray()
        val available = (0 until accounts.length()).any { accounts.getJSONObject(it).optBoolean("enabled") }
        if (!available) {
            throw IllegalStateException(
                "Add and enable a Mozilla account in Settings → Connection → Firefox VPN before connecting."
            )
        }
        api("POST", "/api/power", JSONObject().put("on", true).toString())
        val deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(30)
        while (System.nanoTime() < deadline) {
            try {
                Socket().use { it.connect(InetSocketAddress("127.0.0.1", PROXY_PORT), 250) }
                Log.i(TAG, "Firefox SOCKS ready on $PROXY_PORT")
                return
            } catch (_: Exception) {
                Thread.sleep(150)
            }
        }
        try {
            api("POST", "/api/power", JSONObject().put("on", false).toString())
        } catch (_: Exception) {
        }
        throw IllegalStateException("Firefox VPN did not open its local SOCKS5 listener on 127.0.0.1:$PROXY_PORT.")
    }

    private fun setUpstreamProxy(address: String) {
        val view = JSONObject(api("GET", "/api/settings", null))
        val cfg = view.optJSONObject("config")
            ?: throw IllegalStateException("Firefox VPN core returned no settings config for upstream proxy")
        val network = cfg.optJSONObject("network") ?: JSONObject().also { cfg.put("network", it) }
        network.put("upstream_proxy_enabled", address.isNotBlank())
        network.put("upstream_proxy", address.trim())
        network.put("upstream_proxy_type", "socks5")
        network.put("upstream_proxy_username", "")
        network.put("upstream_proxy_password", "")
        api("PUT", "/api/settings", JSONObject().put("config", cfg).toString())
    }

    /** Kill the core process entirely; it restarts lazily on next use. */
    fun stopCore() {
        val proc = synchronized(lock) {
            val p = process; process = null; token = ""; configured = false; p
        }
        try {
            proc?.destroy()
            if (proc?.waitFor(3, java.util.concurrent.TimeUnit.SECONDS) == false) proc.destroyForcibly()
        } catch (_: Exception) {}
    }

    fun stopProxy() {
        if (!isRunning) return
        try {
            api("POST", "/api/power", JSONObject().put("on", false).toString())
        } catch (e: Exception) {
            Log.w(TAG, "Firefox power off: $e")
        }
    }
}
