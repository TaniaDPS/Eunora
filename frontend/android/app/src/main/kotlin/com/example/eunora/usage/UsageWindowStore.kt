package com.example.eunora.usage

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID

/** One owner at a time; only category aggregates, bounded to the last 24 hours. */
class UsageWindowStore(context: Context, name: String = "eunora_usage_v1") {
    private val prefs = context.getSharedPreferences(name, Context.MODE_PRIVATE)
    var owner: String = prefs.getString("owner", "") ?: ""
        private set
    var paused: Boolean = prefs.getBoolean("paused", false)
        private set
    // Old versions used a manual pause; new pauses are only a revocation guard.
    private var revocationGuard = prefs.getBoolean("revocation_guard", false)
    var dropped = prefs.getInt("dropped", 0)
        private set
    var pauseVersion = prefs.getLong("pause_version", 0)
        private set
    var healthy = true
        private set
    private var rows = try { JSONArray(prefs.getString("windows", "[]")) } catch (_: Exception) { healthy = false; JSONArray() }
    val lastEnd: Long get() = if (rows.length() == 0) 0 else rows.getJSONObject(rows.length() - 1).getLong("window_end_ms")

    private fun persist() {
        check(healthy) { "Unavailable aggregate storage" }
        check(prefs.edit().putString("owner", owner).putBoolean("paused", paused)
            .putBoolean("revocation_guard", revocationGuard)
            .putInt("dropped", dropped).putLong("pause_version", pauseVersion).putString("windows", rows.toString()).commit()) {
            "Could not persist usage aggregates"
        }
    }

    fun bind(profile: String) {
        if (owner == profile) return
        owner = profile
        rows = JSONArray()
        paused = false
        revocationGuard = false
        dropped = 0
        pauseVersion = 0
        persist()
    }

    // Internal privacy guard: set before sending an explicit revocation.
    fun setPaused(value: Boolean) {
        paused = value; revocationGuard = value; pauseVersion++; persist()
    }

    /** Called only after a fresh, eligible daily-use policy was confirmed. */
    fun recoverLegacyPause() {
        if (paused && !revocationGuard) {
            paused = false; pauseVersion++; persist()
        }
    }

    fun forget(profile: String) {
        if (owner != profile) return
        check(prefs.edit().clear().commit())
        owner = ""
        rows = JSONArray()
        paused = true
        revocationGuard = true
        dropped = 0
        pauseVersion = 0
        healthy = true
    }

    fun append(window: UsageWindow, now: Long) {
        require(window.start >= lastEnd)
        val categoryRows = JSONArray()
        window.categories.toSortedMap().forEach { (category, usage) ->
            categoryRows.put(JSONObject().put("category", category)
                .put("duration_ms", usage.milliseconds).put("opening_count", usage.openings))
        }
        val id = UUID.nameUUIDFromBytes("$owner|${window.start}|${window.end}|$USAGE_MAPPING".toByteArray(Charsets.UTF_8)).toString()
        val next = JSONArray()
        for (i in 0 until rows.length()) {
            val row = rows.getJSONObject(i)
            if (row.getLong("window_end_ms") > now - 86_400_000L) next.put(row)
        }
        next.put(JSONObject().put("id", id)
            .put("window_start_ms", window.start).put("window_end_ms", window.end)
            .put("focus_session_id", window.focusId ?: JSONObject.NULL)
            .put("context_known", window.contextKnown)
            .put("capture_context", window.captureContext ?: JSONObject.NULL)
            .put("category_taxonomy_version", USAGE_TAXONOMY).put("mapping_version", USAGE_MAPPING)
            .put("categories", categoryRows).put("unobserved_ms", window.unobserved)
            .put("idle_ms", window.idle).put("excluded_ms", window.excluded))
        while (next.length() > 4096) { next.remove(0); dropped++ }
        rows = next
        persist()
    }

    /** Late phase information must never attribute a mixed window to work. */
    fun invalidateContextAfter(boundary: Long) {
        for (i in 0 until rows.length()) {
            val row = rows.getJSONObject(i)
            if (row.getLong("window_end_ms") > boundary) {
                row.put("focus_session_id", JSONObject.NULL).put("context_known", false)
                if (row.optString("capture_context") == "general_usage_v1") row.put("capture_context", "invalid_general")
            }
        }
        persist()
    }

    fun snapshot(profile: String, now: Long): Map<String, Any?> {
        if (profile != owner) return mapOf("windows" to emptyList<Any>(), "dropped_windows" to 0)
        val values = mutableListOf<Map<String, Any?>>()
        for (i in 0 until rows.length()) {
            val row = rows.getJSONObject(i)
            if (row.getLong("window_end_ms") <= now - 86_400_000L) continue
            values.add(jsonMap(row))
        }
        return mapOf("windows" to values, "dropped_windows" to dropped, "paused" to paused, "pause_version" to pauseVersion,
            "last_capture_ms" to values.lastOrNull()?.get("window_end_ms"))
    }

    private fun jsonMap(value: JSONObject): Map<String, Any?> = value.keys().asSequence().associateWith { key ->
        when (val item = value.get(key)) {
            JSONObject.NULL -> null
            is JSONObject -> jsonMap(item)
            is JSONArray -> (0 until item.length()).map { i ->
                val child = item.get(i)
                if (child is JSONObject) jsonMap(child) else child
            }
            else -> item
        }
    }
}
