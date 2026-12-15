package com.honlnk.heying

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class KeymapLayoutTest {
    private val rows = listOf("qwertyuiop", "asdfghjkl", "zxcvbnm")
    private val insets = listOf(0f, 0.25f, 0.75f)

    @Test
    fun scaleUses92PercentWidthWithCap() {
        // 1080px 宽、density 3.0：基准宽 1794px，92% = 993.6/1794 ≈ 0.5538
        val scale = KeymapLayout.computeScale(1080, 3f)
        assertEquals(1080 * 0.92f / (598f * 3f), scale, 0.0001f)

        // 超宽屏幕时封顶 1.3
        assertEquals(1.3f, KeymapLayout.computeScale(3000, 3f), 0.0001f)
    }

    @Test
    fun baseLayoutMatchesMacOSGeometry() {
        val layout = KeymapLayout(1f, 1f, rows, insets)
        // 键盘宽 = (10 * 56 - 6 + 20) = 574；面板宽 = 574 + 24 = 598
        assertEquals(574f, layout.keyboardWidth, 0.001f)
        assertEquals(598f, layout.panelWidth, 0.001f)
        // 键盘高 = 3 * 70 - 6 + 20 = 224；面板高 = 36 + 224 + 24 = 284
        assertEquals(224f, layout.keyboardHeight, 0.001f)
        assertEquals(284f, layout.panelHeight, 0.001f)
        assertEquals(598, layout.panelWidthPx)
        assertEquals(284, layout.panelHeightPx)
    }

    @Test
    fun rowsAreStaggeredLikeMacOS() {
        val layout = KeymapLayout(1f, 1f, rows, insets)
        val q = layout.keyRect(0, 0)
        val a = layout.keyRect(1, 0)
        val z = layout.keyRect(2, 0)
        assertEquals(0f, a.left - q.left - 0.25f * 56f, 0.001f)
        assertEquals(0f, z.left - q.left - 0.75f * 56f, 0.001f)
        assertEquals(0f, a.top - q.top - 70f, 0.001f)
        assertEquals(0f, z.top - q.top - 140f, 0.001f)
    }

    @Test
    fun keysStayInsideKeyboardAndPanel() {
        val layout = KeymapLayout(1.3f, 3f, rows, insets)
        val keyboard = layout.keyboardRect()
        for (row in rows.indices) {
            for (column in rows[row].indices) {
                val key = layout.keyRect(row, column)
                assertTrue(key.left >= keyboard.left)
                assertTrue(key.right <= keyboard.right)
                assertTrue(key.top >= keyboard.top)
                assertTrue(key.bottom <= keyboard.bottom)
            }
        }
        val close = layout.closeRect()
        assertTrue(close.left >= 0f && close.right <= layout.panelWidth)
        assertTrue(close.top >= 0f && close.bottom <= layout.panelHeight)
        // 关闭按钮不与键盘区域重叠
        assertTrue(close.bottom <= keyboard.top + 0.01f || close.top >= keyboard.bottom)
    }

    @Test
    fun closeRectDoesNotOverlapFirstKeyRow() {
        val layout = KeymapLayout(1f, 1f, rows, insets)
        val close = layout.closeRect()
        val firstKey = layout.keyRect(0, 0)
        assertTrue(close.bottom <= firstKey.top)
    }
}
