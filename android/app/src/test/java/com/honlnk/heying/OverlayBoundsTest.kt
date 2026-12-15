package com.honlnk.heying

import org.junit.Assert.assertEquals
import org.junit.Test

class OverlayBoundsTest {
    private val bounds = Bounds(0, 60, 1080, 2340)

    @Test
    fun centersPanelInsideBounds() {
        val (x, y) = OverlayBounds.centered(bounds, 472, 284)
        assertEquals((1080 - 472) / 2, x)
        assertEquals(60 + (2280 - 284) / 2, y)
    }

    @Test
    fun clampsPositionWhenDraggedOutside() {
        val (x, y) = OverlayBounds.clamp(-500, -500, 472, 284, bounds)
        assertEquals(0, x)
        assertEquals(60, y)

        val (x2, y2) = OverlayBounds.clamp(5000, 5000, 472, 284, bounds)
        assertEquals(1080 - 472, x2)
        assertEquals(2340 - 284, y2)
    }

    @Test
    fun oversizedPanelPinsToTopLeft() {
        val (x, y) = OverlayBounds.clamp(100, 100, 2000, 3000, bounds)
        assertEquals(0, x)
        assertEquals(60, y)
    }

    @Test
    fun draggingUsesAbsoluteScreenDelta() {
        // 起拖窗口在 (43, 940)，起拖手指在 (500, 1200)，手指移到 (600, 1100) → 窗口平移 (+100, -100)
        val (x, y) = OverlayBounds.draggedPosition(
            startWindowX = 43, startWindowY = 940,
            startRawX = 500f, startRawY = 1200f,
            rawX = 600f, rawY = 1100f,
            panelWidth = 472, panelHeight = 284, bounds = bounds
        )
        assertEquals(143, x)
        assertEquals(840, y)
    }

    @Test
    fun draggingClampsToAvailableBounds() {
        val (x, y) = OverlayBounds.draggedPosition(
            startWindowX = 43, startWindowY = 940,
            startRawX = 500f, startRawY = 1200f,
            rawX = -5000f, rawY = 9000f,
            panelWidth = 472, panelHeight = 284, bounds = bounds
        )
        assertEquals(0, x)
        assertEquals(2340 - 284, y)
    }
}
