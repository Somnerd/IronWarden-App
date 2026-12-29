package dev.ironwarden.ironwarden_app

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import java.io.OutputStreamWriter
import java.net.HttpURLConnection
import java.net.URL

data class RuntimeConfig(
    val running: Boolean,
    val port: Int,
    val localToken: String,
    val liveGuardEnabled: Boolean,
    val customAiHosts: List<String> = emptyList(),
    val blockedAiHosts: List<String> = emptyList(),
)

data class ScrubResult(
    val ok: Boolean,
    val sanitizedText: String,
    val isBlocked: Boolean,
    val redactionCount: Int,
)

object LoopbackScrubClient {
    const val PREFS_NAME = "ironwarden_runtime"
    const val KEY_RUNNING = "running"
    const val KEY_PORT = "port"
    const val KEY_TOKEN = "local_token"
    const val KEY_LIVE_GUARD = "live_guard_enabled"
    const val KEY_CUSTOM_AI_HOSTS = "custom_ai_hosts"
    const val KEY_BLOCKED_AI_HOSTS = "blocked_ai_hosts"
    const val EXTRA_INITIAL_SCRUB_TEXT = "extra_initial_scrub_text"

    private fun decodeStringList(raw: String?): List<String> {
        if (raw.isNullOrBlank()) return emptyList()
        return try {
            val arr = JSONArray(raw)
            buildList {
                for (i in 0 until arr.length()) {
                    val item = arr.optString(i, "").trim().lowercase()
                    if (item.isNotEmpty()) add(item)
                }
            }
        } catch (_: Exception) {
            emptyList()
        }
    }

    fun readConfig(context: Context): RuntimeConfig {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        return RuntimeConfig(
            running = prefs.getBoolean(KEY_RUNNING, false),
            port = prefs.getInt(KEY_PORT, 8080),
            localToken = prefs.getString(KEY_TOKEN, "") ?: "",
            liveGuardEnabled = prefs.getBoolean(KEY_LIVE_GUARD, false),
            customAiHosts = decodeStringList(prefs.getString(KEY_CUSTOM_AI_HOSTS, null)),
            blockedAiHosts = decodeStringList(prefs.getString(KEY_BLOCKED_AI_HOSTS, null)),
        )
    }

    fun scrub(
        config: RuntimeConfig,
        text: String,
        previewOnly: Boolean,
    ): ScrubResult {
        if (!config.running || config.localToken.isEmpty() || text.isEmpty()) {
            return ScrubResult(ok = false, sanitizedText = text, isBlocked = false, redactionCount = 0)
        }
        return try {
            val url = URL("http://127.0.0.1:${config.port}/api/v1/scrub")
            val conn = (url.openConnection() as HttpURLConnection).apply {
                requestMethod = "POST"
                connectTimeout = 1500
                readTimeout = 1500
                doOutput = true
                setRequestProperty("Content-Type", "application/json; charset=UTF-8")
                setRequestProperty("Authorization", "Bearer ${config.localToken}")
            }
            val payload = JSONObject().apply {
                put("text", text)
                put("preview_only", previewOnly)
                put("check_injection", !previewOnly)
            }.toString()

            OutputStreamWriter(conn.outputStream, Charsets.UTF_8).use { writer ->
                writer.write(payload)
            }

            if (conn.responseCode != HttpURLConnection.HTTP_OK) {
                return ScrubResult(ok = false, sanitizedText = text, isBlocked = false, redactionCount = 0)
            }

            val body = conn.inputStream.bufferedReader(Charsets.UTF_8).use { it.readText() }
            val json = JSONObject(body)
            val redactions = json.optJSONArray("redactions")
            ScrubResult(
                ok = true,
                sanitizedText = json.optString("sanitized_text", text),
                isBlocked = json.optBoolean("is_blocked", false),
                redactionCount = redactions?.length() ?: 0,
            )
        } catch (_: Exception) {
            ScrubResult(ok = false, sanitizedText = text, isBlocked = false, redactionCount = 0)
        }
    }

    fun restore(config: RuntimeConfig, text: String): String {
        if (!config.running || config.localToken.isEmpty() || text.isEmpty()) {
            return text
        }
        return try {
            val url = URL("http://127.0.0.1:${config.port}/api/v1/restore")
            val conn = (url.openConnection() as HttpURLConnection).apply {
                requestMethod = "POST"
                connectTimeout = 1500
                readTimeout = 1500
                doOutput = true
                setRequestProperty("Content-Type", "application/json; charset=UTF-8")
                setRequestProperty("Authorization", "Bearer ${config.localToken}")
            }
            val payload = JSONObject().apply {
                put("text", text)
            }.toString()
            OutputStreamWriter(conn.outputStream, Charsets.UTF_8).use { writer ->
                writer.write(payload)
            }
            if (conn.responseCode != HttpURLConnection.HTTP_OK) {
                return text
            }
            val body = conn.inputStream.bufferedReader(Charsets.UTF_8).use { it.readText() }
            JSONObject(body).optString("restored_text", text)
        } catch (_: Exception) {
            text
        }
    }
}
