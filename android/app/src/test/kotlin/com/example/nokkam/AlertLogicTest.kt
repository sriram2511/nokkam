package com.example.nokkam

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

private const val M = 60_000L
private const val DAY = "2026-01-05"

private fun config(
    continuous: Boolean = true,
    goals: Boolean = false,
    threshold: Long = 15 * M,
    ignored: Set<String> = emptySet(),
    daily: Long? = null,
    apps: Map<String, Long> = emptyMap(),
) = AlertConfig(
    continuousEnabled = continuous,
    goalAlertsEnabled = goals,
    thresholdMs = threshold,
    minBreakMs = 2 * M,
    ignored = ignored,
    dailyTargetMs = daily,
    appTargetsMs = apps,
)

private fun eval(
    intervals: List<Interval>,
    now: Long,
    config: AlertConfig,
    state: AlertState = AlertState(),
) = AlertLogic.evaluate(intervals, now, 0, DAY, config, state)

class ContinuousAlertTest {
    @Test
    fun `alerts when an ongoing run reaches the threshold`() {
        val r = eval(listOf(Interval("a", 0, 15 * M, ongoing = true)), 15 * M, config())
        assertEquals(listOf(Alert.Continuous("a", 15 * M)), r.alerts)
    }

    @Test
    fun `does not alert below the threshold and asks for a recheck`() {
        val r = eval(listOf(Interval("a", 0, 10 * M, ongoing = true)), 10 * M, config())
        assertTrue(r.alerts.isEmpty())
        assertEquals(5 * M, r.nextCheckInMs)
    }

    @Test
    fun `does not alert for a run that already ended`() {
        val r = eval(listOf(Interval("a", 0, 20 * M)), 30 * M, config())
        assertTrue(r.alerts.isEmpty())
        assertNull(r.nextCheckInMs)
    }

    @Test
    fun `alerts once for the same run`() {
        val i = listOf(Interval("a", 0, 15 * M, ongoing = true))
        val first = eval(i, 15 * M, config())
        val again = eval(listOf(Interval("a", 0, 20 * M, ongoing = true)), 20 * M, config(), first.state)
        assertEquals(1, first.alerts.size)
        assertTrue(again.alerts.isEmpty())
    }

    @Test
    fun `a new run after a real break alerts again`() {
        val first = eval(listOf(Interval("a", 0, 16 * M, ongoing = true)), 16 * M, config())
        val second = eval(
            listOf(Interval("a", 0, 16 * M), Interval("a", 30 * M, 46 * M, ongoing = true)),
            46 * M,
            config(),
            first.state,
        )
        assertEquals(1, second.alerts.size)
    }

    @Test
    fun `a short break does not reset the run`() {
        val i = listOf(Interval("a", 0, 8 * M), Interval("a", 9 * M, 16 * M, ongoing = true))
        assertEquals(1, eval(i, 16 * M, config()).alerts.size)
    }

    @Test
    fun `ignored apps never alert`() {
        val r = eval(
            listOf(Interval("maps", 0, 40 * M, ongoing = true)),
            40 * M,
            config(ignored = setOf("maps")),
        )
        assertTrue(r.alerts.isEmpty())
        assertNull(r.nextCheckInMs)
    }

    @Test
    fun `threshold is configurable`() {
        val i = listOf(Interval("a", 0, 5 * M, ongoing = true))
        assertEquals(1, eval(i, 5 * M, config(threshold = 5 * M)).alerts.size)
        assertTrue(eval(i, 5 * M, config(threshold = 30 * M)).alerts.isEmpty())
    }

    @Test
    fun `disabled continuous alerts stay silent`() {
        val r = eval(listOf(Interval("a", 0, 60 * M, ongoing = true)), 60 * M, config(continuous = false))
        assertTrue(r.alerts.isEmpty())
    }

    @Test
    fun `total daily usage alone never triggers a continuous alert`() {
        val i = listOf(
            Interval("a", 0, 10 * M),
            Interval("a", 30 * M, 40 * M),
            Interval("a", 60 * M, 70 * M, ongoing = true),
        )
        assertTrue(eval(i, 70 * M, config()).alerts.isEmpty())
    }
}

class GoalAlertTest {
    private val goals = config(continuous = false, goals = true, daily = 60 * M, apps = mapOf("a" to 20 * M))

    @Test
    fun `daily target alerts when reached`() {
        val r = eval(listOf(Interval("a", 0, 30 * M), Interval("b", 30 * M, 60 * M)), 60 * M, goals)
        val keys = r.alerts.filterIsInstance<Alert.Goal>().map { it.key }
        assertTrue(TOTAL_GOAL_KEY in keys)
    }

    @Test
    fun `app target alerts only for that app`() {
        val r = eval(listOf(Interval("a", 0, 20 * M), Interval("b", 20 * M, 30 * M)), 30 * M, goals)
        assertEquals(listOf("a"), r.alerts.filterIsInstance<Alert.Goal>().map { it.key })
    }

    @Test
    fun `below target is silent`() {
        val r = eval(listOf(Interval("a", 0, 19 * M)), 19 * M, goals)
        assertTrue(r.alerts.isEmpty())
    }

    @Test
    fun `a goal notifies once per day`() {
        val i = listOf(Interval("a", 0, 25 * M))
        val first = eval(i, 25 * M, goals)
        val again = eval(i, 26 * M, goals, first.state)
        assertEquals(1, first.alerts.size)
        assertTrue(again.alerts.isEmpty())
    }

    @Test
    fun `a goal notifies again on the next day`() {
        val i = listOf(Interval("a", 0, 25 * M))
        val first = eval(i, 25 * M, goals)
        val next = AlertLogic.evaluate(i, 25 * M, 0, "2026-01-06", goals, first.state)
        assertEquals(1, next.alerts.size)
    }

    @Test
    fun `usage before today's start does not count`() {
        val i = listOf(Interval("a", -30 * M, 5 * M))
        val r = AlertLogic.evaluate(i, 5 * M, 0, DAY, goals, AlertState())
        assertTrue(r.alerts.isEmpty())
    }

    @Test
    fun `goal alerts disabled stay silent`() {
        val r = eval(listOf(Interval("a", 0, 90 * M)), 90 * M, goals.copy(goalAlertsEnabled = false))
        assertTrue(r.alerts.isEmpty())
    }

    @Test
    fun `continuous and goal alerts keep separate state`() {
        val both = goals.copy(continuousEnabled = true)
        val r = eval(listOf(Interval("a", 0, 25 * M, ongoing = true)), 25 * M, both)
        assertEquals(2, r.alerts.size)
        val again = eval(listOf(Interval("a", 0, 26 * M, ongoing = true)), 26 * M, both, r.state)
        assertTrue(again.alerts.isEmpty())
    }
}
