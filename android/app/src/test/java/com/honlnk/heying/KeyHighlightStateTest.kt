package com.honlnk.heying

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class KeyHighlightStateTest {
    private val state = KeyHighlightState(holdMs = 140, fadeMs = 500)

    @Test
    fun hitIsFullIntensityDuringHold() {
        state.hit('q', 1000)
        assertEquals(1f, state.intensity('q', 1000), 0.0001f)
        assertEquals(1f, state.intensity('q', 1140), 0.0001f)
    }

    @Test
    fun intensityFadesLinearlyAfterHold() {
        state.hit('q', 1000)
        assertEquals(0.5f, state.intensity('q', 1390), 0.0001f)
        assertEquals(0f, state.intensity('q', 1640), 0.0001f)
    }

    @Test
    fun multipleLettersHighlightIndependently() {
        state.hit('a', 1000)
        state.hit('b', 1100)
        assertEquals(1f, state.intensity('a', 1100), 0.0001f)
        assertEquals(1f, state.intensity('b', 1100), 0.0001f)
        assertEquals(0.2f, state.intensity('a', 1540), 0.0001f)
        assertEquals(0.4f, state.intensity('b', 1540), 0.0001f)
    }

    @Test
    fun repeatedHitRestartsFade() {
        state.hit('q', 1000)
        state.hit('q', 1300)
        assertEquals(1f, state.intensity('q', 1300), 0.0001f)
    }

    @Test
    fun pruneRemovesExpiredLettersAndKeepsActiveOnes() {
        state.hit('a', 1000)
        state.hit('b', 1200)
        state.prune(1250)
        assertFalse(state.isEmpty())
        state.prune(1400)
        // a 在 1000+640=1640 过期，此时 b 仍高亮
        assertEquals(0f, state.intensity('a', 1700), 0.0001f)
        assertEquals(0f, state.intensity('b', 1900), 0.0001f)
        state.prune(1900)
        assertTrue(state.isEmpty())
    }

    @Test
    fun nonLetterIsIgnored() {
        state.hit('你', 1000)
        state.hit('1', 1000)
        assertTrue(state.isEmpty())
    }
}
