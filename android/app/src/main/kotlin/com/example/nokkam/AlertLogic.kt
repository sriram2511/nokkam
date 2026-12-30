package com.example.nokkam

/** Key used for the daily total target in [AlertConfig] and [AlertState]. */
const val TOTAL_GOAL_KEY = "__total__"

data class AlertConfig(
    val continuousEnabled: Boolean = false,
    val goalAlertsEnabled: Boolean = false,
    val thresholdMs: Long = 15 * 60_000L,
    val minBreakMs: Long = 2 * 60_000L,
    val ignored: Set<String> = emptySet(),
    val dailyTargetMs: Long? = null,
    val appTargetsMs: Map<String, Long> = emptyMap(),
) {
    val anyEnabled: Boolean get() = continuousEnabled || goalAlertsEnabled
}

/**
 * What has already been notified. Persisted by the caller, so a restart or a
 * second check never repeats a notification.
 */
data class AlertState(
    /** Package to the time we last sent a continuous-usage alert for it. */
    val lastContinuousAlertAt: Map<String, Long> = emptyMap(),
    /** Goal key (package or [TOTAL_GOAL_KEY]) to the day key we notified on. */
    val goalNotifiedDay: Map<String, String> = emptyMap(),
)

sealed class Alert {
    data class Continuous(val pkg: String, val runMs: Long) : Alert()
    data class Goal(val key: String, val usedMs: Long, val targetMs: Long) : Alert()
}

data class Evaluation(
    val alerts: List<Alert>,
    val state: AlertState,
    /** When to look again to catch a run reaching the threshold, or null. */
    val nextCheckInMs: Long?,
)

object AlertLogic {
    /**
     * Decides which notifications are due. [intervals] must be unclipped and
     * cover at least the start of today plus enough lead time for the longest
     * run you want to see from its start. [now] is the window end used to fold
     * them. Each continuous run alerts once, each goal alerts once per day.
     */
    fun evaluate(
        intervals: List<Interval>,
        now: Long,
        dayStart: Long,
        dayKey: String,
        config: AlertConfig,
        state: AlertState,
    ): Evaluation {
        val alerts = ArrayList<Alert>()
        val lastAlert = HashMap(state.lastContinuousAlertAt)
        val goalDay = HashMap(state.goalNotifiedDay)
        var next: Long? = null

        if (config.continuousEnabled) {
            val candidates = intervals.filter { it.pkg !in config.ignored }
            for (run in UsageLogic.runs(candidates, config.minBreakMs)) {
                if (!run.ongoing) continue
                val length = now - run.start
                val notifiedAt = lastAlert[run.pkg]
                val alreadyAlerted = notifiedAt != null && run.start <= notifiedAt
                if (alreadyAlerted) continue
                if (length >= config.thresholdMs) {
                    alerts.add(Alert.Continuous(run.pkg, length))
                    lastAlert[run.pkg] = now
                } else {
                    val wait = config.thresholdMs - length
                    next = if (next == null) wait else minOf(next, wait)
                }
            }
        }

        if (config.goalAlertsEnabled) {
            val totals = UsageLogic.totalsByPackage(intervals, dayStart, now)
            val total = totals.values.sum()
            val daily = config.dailyTargetMs
            if (daily != null && total >= daily && goalDay[TOTAL_GOAL_KEY] != dayKey) {
                alerts.add(Alert.Goal(TOTAL_GOAL_KEY, total, daily))
                goalDay[TOTAL_GOAL_KEY] = dayKey
            }
            for ((pkg, target) in config.appTargetsMs) {
                val used = totals[pkg] ?: 0L
                if (used >= target && goalDay[pkg] != dayKey) {
                    alerts.add(Alert.Goal(pkg, used, target))
                    goalDay[pkg] = dayKey
                }
            }
        }
        return Evaluation(alerts, AlertState(lastAlert, goalDay), next)
    }
}
