package com.example.nokkam

/**
 * Pure usage maths. No Android classes, so it runs in plain JVM unit tests.
 *
 * Three ideas are kept apart on purpose:
 *  - foreground time: how long an app was the resumed app (per package),
 *  - screen-interactive time: how long the screen was on, whatever was shown,
 *  - continuous runs: stretches of one app with no break of at least the
 *    minimum break length. A run is not the same thing as daily total.
 *
 * All of it is derived from UsageEvents, which Android may deliver late or in
 * batches, so every number is approximate.
 */
object EventType {
    const val FOREGROUND = 1 // MOVE_TO_FOREGROUND / ACTIVITY_RESUMED
    const val BACKGROUND = 2 // MOVE_TO_BACKGROUND / ACTIVITY_PAUSED
    const val SCREEN_INTERACTIVE = 15
    const val SCREEN_NON_INTERACTIVE = 16
    const val DEVICE_SHUTDOWN = 26
}

data class RawEvent(
    val pkg: String,
    val cls: String?,
    val type: Int,
    val ts: Long,
)

/**
 * A stretch where [pkg] was in the foreground. [ongoing] means no closing
 * event was seen before the end of the queried window.
 */
data class Interval(
    val pkg: String,
    val start: Long,
    val end: Long,
    val ongoing: Boolean = false,
) {
    val duration: Long get() = end - start
}

/** A continuous run of one app. See [UsageLogic.runs]. */
data class Run(
    val pkg: String,
    val start: Long,
    val end: Long,
    val ongoing: Boolean,
) {
    val duration: Long get() = end - start
}

object UsageLogic {
    /** Pause then resume inside one app within this gap counts as one stretch. */
    const val MERGE_GAP_MS = 1_000L

    /**
     * Turns events into foreground intervals. Events must cover some time
     * before the range you care about, so a stretch that began earlier is
     * seen from its start. Intervals still open at [windowEnd] are closed
     * there and marked ongoing. Screen-off and shutdown close every open
     * interval, which protects against a missing background event.
     */
    fun fold(
        events: List<RawEvent>,
        windowEnd: Long,
        excluded: Set<String>,
    ): List<Interval> {
        val out = ArrayList<Interval>()
        val lastIndex = HashMap<String, Int>()
        val active = HashMap<String, MutableSet<String>>()
        val openSince = HashMap<String, Long>()

        fun add(pkg: String, start: Long, end: Long, ongoing: Boolean) {
            if (end <= start) return
            val idx = lastIndex[pkg]
            if (idx != null) {
                val prev = out[idx]
                if (start >= prev.end && start - prev.end <= MERGE_GAP_MS) {
                    out[idx] = Interval(pkg, prev.start, end, ongoing)
                    return
                }
            }
            out.add(Interval(pkg, start, end, ongoing))
            lastIndex[pkg] = out.lastIndex
        }

        fun closeAll(ts: Long) {
            for ((pkg, since) in openSince) add(pkg, since, ts, false)
            openSince.clear()
            active.clear()
        }

        for (e in events.sortedBy { it.ts }) {
            if (e.ts > windowEnd) break
            when (e.type) {
                EventType.FOREGROUND -> {
                    if (e.pkg in excluded) continue
                    val set = active.getOrPut(e.pkg) { HashSet() }
                    if (set.isEmpty()) openSince[e.pkg] = e.ts
                    set.add(e.cls ?: "")
                }
                EventType.BACKGROUND -> {
                    val set = active[e.pkg] ?: continue
                    set.remove(e.cls ?: "")
                    if (set.isEmpty()) {
                        val since = openSince.remove(e.pkg)
                        active.remove(e.pkg)
                        if (since != null) add(e.pkg, since, e.ts, false)
                    }
                }
                EventType.SCREEN_NON_INTERACTIVE, EventType.DEVICE_SHUTDOWN ->
                    closeAll(e.ts)
            }
        }
        for ((pkg, since) in openSince) add(pkg, since, windowEnd, true)
        return out.sortedBy { it.start }
    }

    /** Intervals cut to [from, to]. Empty results are dropped. */
    fun clip(intervals: List<Interval>, from: Long, to: Long): List<Interval> =
        intervals.mapNotNull {
            val s = maxOf(it.start, from)
            val e = minOf(it.end, to)
            if (e > s) Interval(it.pkg, s, e, it.ongoing && it.end <= to) else null
        }

    /** Foreground milliseconds per package inside [from, to]. */
    fun totalsByPackage(
        intervals: List<Interval>,
        from: Long,
        to: Long,
    ): Map<String, Long> {
        val totals = HashMap<String, Long>()
        for (i in clip(intervals, from, to)) {
            totals[i.pkg] = (totals[i.pkg] ?: 0L) + i.duration
        }
        return totals
    }

    /**
     * Approximate app opens: stretches that began inside [from, to). A stretch
     * that was already open at [from] is not counted again.
     */
    fun opensByPackage(
        intervals: List<Interval>,
        from: Long,
        to: Long,
    ): Map<String, Int> {
        val opens = HashMap<String, Int>()
        for (i in intervals) {
            if (i.start in from until to) {
                opens[i.pkg] = (opens[i.pkg] ?: 0) + 1
            }
        }
        return opens
    }

    /**
     * Milliseconds the screen was interactive inside [from, to], or null when
     * the events contain no screen state at all (older Android, or no data).
     */
    fun screenInteractiveMs(events: List<RawEvent>, from: Long, to: Long): Long? {
        val screen = events
            .filter {
                it.type == EventType.SCREEN_INTERACTIVE ||
                    it.type == EventType.SCREEN_NON_INTERACTIVE
            }
            .sortedBy { it.ts }
        if (screen.isEmpty()) return null

        var total = 0L
        // The first event tells us the state before it.
        var onSince: Long? =
            if (screen.first().type == EventType.SCREEN_NON_INTERACTIVE) from else null
        for (e in screen) {
            if (e.ts > to) break
            if (e.type == EventType.SCREEN_INTERACTIVE) {
                if (onSince == null) onSince = e.ts
            } else {
                val since = onSince
                if (since != null) total += overlap(since, e.ts, from, to)
                onSince = null
            }
        }
        val since = onSince
        if (since != null) total += overlap(since, to, from, to)
        return total
    }

    private fun overlap(s: Long, e: Long, from: Long, to: Long): Long =
        maxOf(0L, minOf(e, to) - maxOf(s, from))

    /**
     * Continuous runs per app. Two stretches of the same app belong to one run
     * when the gap between them is shorter than [minBreakMs]. Time in other
     * apps during that gap does not matter: a break is time away from this app.
     * The run length is the span from its first start to its last end.
     */
    fun runs(intervals: List<Interval>, minBreakMs: Long): List<Run> {
        val out = ArrayList<Run>()
        for ((pkg, list) in intervals.groupBy { it.pkg }) {
            var cur: Run? = null
            for (i in list.sortedBy { it.start }) {
                val c = cur
                if (c != null && i.start - c.end < minBreakMs) {
                    cur = Run(pkg, c.start, maxOf(c.end, i.end), i.ongoing)
                } else {
                    if (c != null) out.add(c)
                    cur = Run(pkg, i.start, i.end, i.ongoing)
                }
            }
            if (cur != null) out.add(cur)
        }
        return out.sortedBy { it.start }
    }
}
