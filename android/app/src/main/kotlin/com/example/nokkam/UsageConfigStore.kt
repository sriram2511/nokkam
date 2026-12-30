package com.example.nokkam

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject

/**
 * Native copy of the alert settings and what has already been notified.
 *
 * The app database is the source of truth for settings. Dart pushes a copy
 * here whenever they change, because the alarm check can run while the Flutter
 * engine is not running. The notified-state lives only here.
 */
class UsageConfigStore(context: Context) {
    private val prefs =
        context.applicationContext.getSharedPreferences("usage_monitor", Context.MODE_PRIVATE)

    fun saveConfig(map: Map<*, *>) {
        prefs.edit().putString(KEY_CONFIG, JSONObject(map).toString()).apply()
    }

    fun loadConfig(): AlertConfig {
        val raw = prefs.getString(KEY_CONFIG, null) ?: return AlertConfig()
        return try {
            val j = JSONObject(raw)
            val ignored = HashSet<String>()
            j.optJSONArray("ignored")?.let { for (i in 0 until it.length()) ignored.add(it.getString(i)) }
            val targets = HashMap<String, Long>()
            j.optJSONObject("appTargetsMin")?.let {
                for (k in it.keys()) targets[k] = it.getLong(k) * 60_000L
            }
            AlertConfig(
                continuousEnabled = j.optBoolean("continuousEnabled", false),
                goalAlertsEnabled = j.optBoolean("goalAlertsEnabled", false),
                thresholdMs = j.optLong("thresholdMin", 15) * 60_000L,
                minBreakMs = j.optLong("minBreakMin", 2) * 60_000L,
                ignored = ignored,
                dailyTargetMs = if (j.isNull("dailyTargetMin")) null
                else j.getLong("dailyTargetMin") * 60_000L,
                appTargetsMs = targets,
            )
        } catch (e: Exception) {
            AlertConfig() // Corrupt copy: stay silent until Dart pushes a fresh one.
        }
    }

    fun loadState(): AlertState {
        val raw = prefs.getString(KEY_STATE, null) ?: return AlertState()
        return try {
            val j = JSONObject(raw)
            val runs = HashMap<String, Long>()
            j.optJSONObject("runs")?.let { for (k in it.keys()) runs[k] = it.getLong(k) }
            val goals = HashMap<String, String>()
            j.optJSONObject("goals")?.let { for (k in it.keys()) goals[k] = it.getString(k) }
            AlertState(runs, goals)
        } catch (e: Exception) {
            AlertState()
        }
    }

    fun saveState(state: AlertState) {
        val j = JSONObject()
        j.put("runs", JSONObject(state.lastContinuousAlertAt as Map<*, *>))
        j.put("goals", JSONObject(state.goalNotifiedDay as Map<*, *>))
        prefs.edit().putString(KEY_STATE, j.toString()).apply()
    }

    /** `SystemClock.elapsedRealtime` of the pending check, or 0 when none is armed. */
    var nextCheckElapsed: Long
        get() = prefs.getLong(KEY_NEXT, 0L)
        set(v) = prefs.edit().putLong(KEY_NEXT, v).apply()

    var lastCheckAt: Long
        get() = prefs.getLong(KEY_LAST, 0L)
        set(v) = prefs.edit().putLong(KEY_LAST, v).apply()

    /** One of: ok, off, no_usage_access, notifications_blocked, error. */
    var lastStatus: String
        get() = prefs.getString(KEY_STATUS, "off") ?: "off"
        set(v) = prefs.edit().putString(KEY_STATUS, v).apply()

    companion object {
        private const val KEY_CONFIG = "config"
        private const val KEY_STATE = "state"
        private const val KEY_NEXT = "next_check_elapsed"
        private const val KEY_LAST = "last_check_at"
        private const val KEY_STATUS = "last_status"
    }
}
