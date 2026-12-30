package com.example.nokkam

import android.app.AppOpsManager
import android.app.usage.UsageEvents
import android.app.usage.UsageStatsManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Process
import java.util.Calendar

/**
 * The only place that talks to UsageStatsManager. Every query is on demand,
 * and every caller (Dart screens, the alarm check) shares the same filtering.
 */
class UsageSource(private val context: Context) {
    private val usm: UsageStatsManager
        get() = context.getSystemService(Context.USAGE_STATS_SERVICE) as UsageStatsManager

    fun hasAccess(): Boolean {
        val appOps = context.getSystemService(Context.APP_OPS_SERVICE) as AppOpsManager
        val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            appOps.unsafeCheckOpNoThrow(
                AppOpsManager.OPSTR_GET_USAGE_STATS, Process.myUid(), context.packageName
            )
        } else {
            @Suppress("DEPRECATION")
            appOps.checkOpNoThrow(
                AppOpsManager.OPSTR_GET_USAGE_STATS, Process.myUid(), context.packageName
            )
        }
        return mode == AppOpsManager.MODE_ALLOWED
    }

    /**
     * Left out of every total, history view and alert: the launcher (always
     * "in the foreground" between apps), System UI, and NOKKAM itself.
     */
    fun excludedPackages(): Set<String> {
        val excluded = HashSet<String>()
        excluded.add(context.packageName)
        excluded.add("com.android.systemui")
        val home = context.packageManager.resolveActivity(
            Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME),
            PackageManager.MATCH_DEFAULT_ONLY,
        )?.activityInfo?.packageName
        if (home != null) excluded.add(home)
        return excluded
    }

    /** Events in [from, to], oldest first, reduced to the types we use. */
    fun events(from: Long, to: Long): List<RawEvent> {
        val out = ArrayList<RawEvent>()
        val events = usm.queryEvents(from, to)
        val e = UsageEvents.Event()
        while (events.hasNextEvent()) {
            events.getNextEvent(e)
            val type = e.eventType
            if (type != EventType.FOREGROUND &&
                type != EventType.BACKGROUND &&
                type != EventType.SCREEN_INTERACTIVE &&
                type != EventType.SCREEN_NON_INTERACTIVE &&
                type != EventType.DEVICE_SHUTDOWN
            ) continue
            out.add(RawEvent(e.packageName ?: "", e.className, type, e.timeStamp))
        }
        return out
    }

    /**
     * Android's own per-day aggregate, used only as a sanity check against
     * the event-based total. It buckets differently, so it will not match
     * exactly. Null when Android returns nothing.
     */
    fun aggregateForegroundMs(from: Long, to: Long, excluded: Set<String>): Long? {
        val stats = usm.queryUsageStats(UsageStatsManager.INTERVAL_DAILY, from, to)
        val buckets = stats.filter {
            it.packageName !in excluded && it.firstTimeStamp >= from && it.firstTimeStamp < to
        }
        if (buckets.isEmpty()) return null
        return buckets.sumOf { it.totalTimeInForeground }
    }

    private val labels = HashMap<String, String>()

    fun label(pkg: String): String = labels.getOrPut(pkg) {
        try {
            val info = context.packageManager.getApplicationInfo(pkg, 0)
            context.packageManager.getApplicationLabel(info).toString()
        } catch (e: PackageManager.NameNotFoundException) {
            pkg
        }
    }

    companion object {
        /** Events are read this far before a range so a stretch that began earlier is seen from its start. */
        const val LOOKBACK_MS = 6 * 60 * 60 * 1000L

        fun startOfDay(ts: Long): Long = Calendar.getInstance().apply {
            timeInMillis = ts
            set(Calendar.HOUR_OF_DAY, 0)
            set(Calendar.MINUTE, 0)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }.timeInMillis

        fun dayKey(ts: Long): String {
            val c = Calendar.getInstance().apply { timeInMillis = ts }
            return "%04d-%02d-%02d".format(
                c.get(Calendar.YEAR), c.get(Calendar.MONTH) + 1, c.get(Calendar.DAY_OF_MONTH)
            )
        }
    }
}
