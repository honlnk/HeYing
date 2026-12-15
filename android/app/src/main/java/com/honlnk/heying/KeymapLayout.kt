package com.honlnk.heying

import kotlin.math.max
import kotlin.math.min

/** 面板内的矩形（像素）。纯数据类，便于在 JVM 单测中直接验证几何。 */
data class KeyRect(val left: Float, val top: Float, val right: Float, val bottom: Float) {
    val width: Float get() = right - left
    val height: Float get() = bottom - top
    fun contains(x: Float, y: Float): Boolean = x >= left && x <= right && y >= top && y <= bottom
}

/**
 * 悬浮键位面板的尺寸布局。基准尺寸与 macOS `KeymapPanelLayout` / `KeyFaceGeometry` 一致，
 * 整体按 `scale` 等比缩放；顶部栏固定 36dp 以容纳足够大的关闭触控区。
 */
class KeymapLayout(
    val scale: Float,
    val density: Float,
    val rows: List<String>,
    val rowInsets: List<Float>
) {
    val keyWidth: Float = KEY_WIDTH_DP * scale * density
    val keyHeight: Float = KEY_HEIGHT_DP * scale * density
    val keySpacing: Float = KEY_SPACING_DP * scale * density
    val keyPitch: Float = KEY_PITCH_DP * scale * density
    val keyboardPadding: Float = KEYBOARD_PADDING_DP * scale * density
    val panelPadding: Float = PANEL_PADDING_DP * scale * density
    val topBarHeight: Float = TOP_BAR_DP * density
    val cornerRadius: Float = CORNER_RADIUS_DP * scale * density
    val keyCornerRadius: Float = KEY_CORNER_RADIUS_DP * scale * density

    val horizontalPadding: Float = 4f * scale * density
    val verticalPadding: Float = 4f * scale * density
    val cornerBandHeight: Float = max(15.5f, 18f * scale) * density
    val lineSpacing: Float = 1f * scale * density

    val cornerLetterSize: Float = max(8f, 11f * scale) * density
    val initialLineSize: Float = max(9f, 14f * scale) * density
    val singleFinalSize: Float = max(10.5f, 20f * scale) * density
    val doubleFinalSize: Float = max(8.5f, 14.5f * scale) * density

    val closeButtonSize: Float = CLOSE_BUTTON_DP * density
    val closeIconSize: Float = 13f * density

    val totalUnits: Float = rows.indices.maxOfOrNull { rowInsets[it] + rows[it].length } ?: 0f
    val keyboardWidth: Float =
        (totalUnits * KEY_PITCH_DP - KEY_SPACING_DP + 2f * KEYBOARD_PADDING_DP) * scale * density
    val keyboardHeight: Float =
        (rows.size * (KEY_HEIGHT_DP + KEY_SPACING_DP) - KEY_SPACING_DP + 2f * KEYBOARD_PADDING_DP) * scale * density

    val panelWidth: Float = keyboardWidth + 2f * panelPadding
    val panelHeight: Float = topBarHeight + keyboardHeight + 2f * panelPadding

    val panelWidthPx: Int = panelWidth.toInt()
    val panelHeightPx: Int = panelHeight.toInt()

    fun keyboardRect(): KeyRect = KeyRect(
        left = panelPadding,
        top = panelPadding + topBarHeight,
        right = panelPadding + keyboardWidth,
        bottom = panelPadding + topBarHeight + keyboardHeight
    )

    fun keyRect(row: Int, column: Int): KeyRect {
        val inset = if (row in rowInsets.indices) rowInsets[row] else 0f
        val x = panelPadding + keyboardPadding + (inset + column) * keyPitch
        val y = panelPadding + topBarHeight + keyboardPadding + row * (keyHeight + keySpacing)
        return KeyRect(x, y, x + keyWidth, y + keyHeight)
    }

    /** 右上角关闭按钮的触控区域（固定 36dp，不随 scale 缩小）。 */
    fun closeRect(): KeyRect {
        val right = panelWidth - panelPadding
        val left = right - closeButtonSize
        val top = panelPadding
        return KeyRect(left, top, right, top + closeButtonSize)
    }

    companion object {
        const val BASE_PANEL_WIDTH_DP = 598f
        const val KEY_PITCH_DP = 56f
        const val KEY_SPACING_DP = 6f
        const val KEY_WIDTH_DP = 50f
        const val KEY_HEIGHT_DP = 64f
        const val KEYBOARD_PADDING_DP = 10f
        const val PANEL_PADDING_DP = 12f
        const val CORNER_RADIUS_DP = 18f
        const val KEY_CORNER_RADIUS_DP = 7.2f
        const val TOP_BAR_DP = 36f
        const val CLOSE_BUTTON_DP = 36f
        const val MAX_SCALE = 1.3f
        const val MIN_SCALE = 0.35f
        const val WIDTH_FRACTION = 0.92f

        /** 面板宽度取屏幕宽度的 92%，并限制最大放大倍率。 */
        fun computeScale(screenWidthPx: Int, density: Float): Float {
            val baseWidthPx = BASE_PANEL_WIDTH_DP * density
            if (baseWidthPx <= 0f || screenWidthPx <= 0) return 1f
            return min(MAX_SCALE, screenWidthPx * WIDTH_FRACTION / baseWidthPx).coerceAtLeast(MIN_SCALE)
        }
    }
}
