package com.example.nokkam

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

private const val MIN = 60_000L

private fun fg(pkg: String, at: Long, cls: String = "A") =
    RawEvent(pkg, cls, EventType.FOREGROUND, at)

private fun bg(pkg: String, at: Long, cls: String = "A") =
    RawEvent(pkg, cls, EventType.BACKGROUND, at)

private fun screen(on: Boolean, at: Long) = RawEvent(
    "android",
    null,
    if (on) EventType.SCREEN_INTERACTIVE else EventType.SCREEN_NON_INTERACTIVE,
    at,
)

class UsageFoldTest {
    @Test
    fun `pairs foreground and background into one interval`() {
        val r = UsageLogic.fold(listOf(fg("a", 0), bg("a", 10 * MIN)), 60 * MIN, emptySet())
        assertEquals(listOf(Interval("a", 0, 10 * MIN)), r)
    }

    @Test
    fun `interval still open at window end is closed there and ongoing`() {
        val r = UsageLogic.fold(listOf(fg("a", 5 * MIN)), 20 * MIN, emptySet())
        assertEquals(listOf(Interval("a", 5 * MIN, 20 * MIN, ongoing = true)), r)
    }

    @Test
    fun `excluded packages never produce intervals`() {
        val r = UsageLogic.fold(
            listOf(fg("home", 0), bg("home", MIN), fg("a", MIN), bg("a", 2 * MIN)),
            10 * MIN,
            setOf("home"),
        )
        assertEquals(listOf("a"), r.map { it.pkg })
    }

    @Test
    fun `background event without a foreground event is ignored`() {
        val r = UsageLogic.fold(listOf(bg("a", MIN)), 10 * MIN, emptySet())
        assertTrue(r.isEmpty())
    }

    @Test
    fun `two activities of one app are one interval`() {
        val r = UsageLogic.fold(
            listOf(
                fg("a", 0, "A"),
                fg("a", 5 * MIN, "B"), // B resumes before A pauses
                bg("a", 5 * MIN + 10, "A"),
                bg("a", 8 * MIN, "B"),
            ),
            20 * MIN,
            emptySet(),
        )
        assertEquals(listOf(Interval("a", 0, 8 * MIN)), r)
    }

    @Test
    fun `pause then resume within a second is merged`() {
        val r = UsageLogic.fold(
            listOf(fg("a", 0), bg("a", 5 * MIN), fg("a", 5 * MIN + 400, "B"), bg("a", 9 * MIN, "B")),
            20 * MIN,
            emptySet(),
        )
        assertEquals(1, r.size)
        assertEquals(9 * MIN, r.single().end)
    }

    @Test
    fun `screen off closes open intervals when the background event is missing`() {
        val r = UsageLogic.fold(
            listOf(fg("a", 0), screen(false, 4 * MIN), screen(true, 30 * MIN)),
            60 * MIN,
            emptySet(),
        )
        assertEquals(listOf(Interval("a", 0, 4 * MIN)), r)
    }

    @Test
    fun `shutdown closes open intervals`() {
        val r = UsageLogic.fold(
            listOf(fg("a", 0), RawEvent("android", null, EventType.DEVICE_SHUTDOWN, 3 * MIN)),
            60 * MIN,
            emptySet(),
        )
        assertEquals(3 * MIN, r.single().end)
        assertFalse(r.single().ongoing)
    }

    @Test
    fun `events after the window end are ignored and unsorted input is handled`() {
        val r = UsageLogic.fold(
            listOf(bg("a", 6 * MIN), fg("a", MIN), fg("b", 50 * MIN)),
            10 * MIN,
            emptySet(),
        )
        assertEquals(listOf(Interval("a", MIN, 6 * MIN)), r)
    }
}

class UsageAggregationTest {
    private val intervals = listOf(
        Interval("a", 0, 10 * MIN),
        Interval("a", 20 * MIN, 25 * MIN),
        Interval("b", 10 * MIN, 20 * MIN),
    )

    @Test
    fun `totals add intervals per package`() {
        val t = UsageLogic.totalsByPackage(intervals, 0, 60 * MIN)
        assertEquals(15 * MIN, t["a"])
        assertEquals(10 * MIN, t["b"])
    }

    @Test
    fun `totals clip an interval that crosses the range start`() {
        val t = UsageLogic.totalsByPackage(listOf(Interval("a", -5 * MIN, 5 * MIN)), 0, 60 * MIN)
        assertEquals(5 * MIN, t["a"])
    }

    @Test
    fun `totals clip an interval that crosses the range end`() {
        val t = UsageLogic.totalsByPackage(listOf(Interval("a", 55 * MIN, 70 * MIN)), 0, 60 * MIN)
        assertEquals(5 * MIN, t["a"])
    }

    @Test
    fun `opens count only stretches that began in the range`() {
        val i = listOf(Interval("a", -5 * MIN, 5 * MIN), Interval("a", 10 * MIN, 12 * MIN))
        assertEquals(1, UsageLogic.opensByPackage(i, 0, 60 * MIN)["a"])
    }

    @Test
    fun `screen time is null without any screen events`() {
        assertNull(UsageLogic.screenInteractiveMs(listOf(fg("a", 0)), 0, 60 * MIN))
    }

    @Test
    fun `screen time adds on to off pairs`() {
        val e = listOf(screen(true, 0), screen(false, 10 * MIN), screen(true, 20 * MIN), screen(false, 25 * MIN))
        assertEquals(15 * MIN, UsageLogic.screenInteractiveMs(e, 0, 60 * MIN))
    }

    @Test
    fun `screen time counts an on screen still on at the end`() {
        val e = listOf(screen(true, 50 * MIN))
        assertEquals(10 * MIN, UsageLogic.screenInteractiveMs(e, 0, 60 * MIN))
    }

    @Test
    fun `screen time treats a leading off event as on since the range start`() {
        val e = listOf(screen(false, 7 * MIN))
        assertEquals(7 * MIN, UsageLogic.screenInteractiveMs(e, 0, 60 * MIN))
    }

    @Test
    fun `screen time is separate from and can exceed foreground time`() {
        val e = listOf(screen(true, 0), screen(false, 30 * MIN))
        val fgTotal = UsageLogic.totalsByPackage(listOf(Interval("a", 0, 10 * MIN)), 0, 60 * MIN)
            .values.sum()
        assertEquals(30 * MIN, UsageLogic.screenInteractiveMs(e, 0, 60 * MIN))
        assertEquals(10 * MIN, fgTotal)
    }
}

class RunDetectionTest {
    @Test
    fun `a gap shorter than the minimum break keeps one run`() {
        val i = listOf(Interval("a", 0, 5 * MIN), Interval("a", 6 * MIN, 12 * MIN))
        val runs = UsageLogic.runs(i, 2 * MIN)
        assertEquals(1, runs.size)
        assertEquals(12 * MIN, runs.single().duration)
    }

    @Test
    fun `a gap equal to the minimum break ends the run`() {
        val i = listOf(Interval("a", 0, 5 * MIN), Interval("a", 7 * MIN, 12 * MIN))
        assertEquals(2, UsageLogic.runs(i, 2 * MIN).size)
    }

    @Test
    fun `using another app during a short gap does not break the run`() {
        val i = listOf(
            Interval("a", 0, 5 * MIN),
            Interval("b", 5 * MIN, 6 * MIN),
            Interval("a", 6 * MIN, 10 * MIN),
        )
        val a = UsageLogic.runs(i, 2 * MIN).filter { it.pkg == "a" }
        assertEquals(1, a.size)
        assertEquals(10 * MIN, a.single().duration)
    }

    @Test
    fun `a long stay in another app is a break`() {
        val i = listOf(
            Interval("a", 0, 5 * MIN),
            Interval("b", 5 * MIN, 20 * MIN),
            Interval("a", 20 * MIN, 25 * MIN),
        )
        assertEquals(2, UsageLogic.runs(i, 2 * MIN).count { it.pkg == "a" })
    }

    @Test
    fun `run is ongoing only when its last stretch is`() {
        val i = listOf(Interval("a", 0, 5 * MIN), Interval("a", 5 * MIN, 9 * MIN, ongoing = true))
        assertTrue(UsageLogic.runs(i, 2 * MIN).single().ongoing)
        assertFalse(UsageLogic.runs(listOf(Interval("a", 0, 5 * MIN)), 2 * MIN).single().ongoing)
    }

    @Test
    fun `run length is separate from the daily total`() {
        // Two 10 minute stretches 30 minutes apart: 20 minutes of use, no 15 minute run.
        val i = listOf(Interval("a", 0, 10 * MIN), Interval("a", 40 * MIN, 50 * MIN))
        val total = UsageLogic.totalsByPackage(i, 0, 60 * MIN)["a"]
        assertEquals(20 * MIN, total)
        assertEquals(10 * MIN, UsageLogic.runs(i, 2 * MIN).maxOf { it.duration })
    }
}
