package com.honlnk.heying

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class DoubleTapTrackerTest {
    @Test
    fun twoQuickTapsWithinSlopAreDoubleTap() {
        val tracker = DoubleTapTracker(timeoutMs = 300, slop = 100f)
        assertFalse(tracker.onTap(1000, 500f, 800f))
        assertTrue(tracker.onTap(1200, 540f, 830f))
    }

    @Test
    fun tapsOutsideTimeoutAreNotDoubleTap() {
        val tracker = DoubleTapTracker(timeoutMs = 300, slop = 100f)
        assertFalse(tracker.onTap(1000, 500f, 800f))
        assertFalse(tracker.onTap(1400, 500f, 800f))
        // 第三下与第二下时间接近，应触发双击
        assertTrue(tracker.onTap(1500, 500f, 800f))
    }

    @Test
    fun tapsTooFarApartAreNotDoubleTap() {
        val tracker = DoubleTapTracker(timeoutMs = 300, slop = 100f)
        assertFalse(tracker.onTap(1000, 500f, 800f))
        assertFalse(tracker.onTap(1100, 700f, 800f))
    }

    @Test
    fun dragResetsPendingTap() {
        val tracker = DoubleTapTracker(timeoutMs = 300, slop = 100f)
        assertFalse(tracker.onTap(1000, 500f, 800f))
        tracker.reset()
        assertFalse(tracker.onTap(1100, 500f, 800f))
    }

    @Test
    fun doubleTapClearsStateSoThirdTapStartsNewPair() {
        val tracker = DoubleTapTracker(timeoutMs = 300, slop = 100f)
        assertFalse(tracker.onTap(1000, 500f, 800f))
        assertTrue(tracker.onTap(1100, 500f, 800f))
        assertFalse(tracker.onTap(1200, 500f, 800f))
        assertTrue(tracker.onTap(1300, 500f, 800f))
    }
}
