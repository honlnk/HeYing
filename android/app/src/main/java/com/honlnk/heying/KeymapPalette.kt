package com.honlnk.heying

import android.graphics.Color
import kotlin.math.roundToInt

/** sRGB 颜色分量（0...1），与 macOS `RGBColor` / `KeyFacePalette` 保持同一套色值。 */
data class RgbColor(val red: Float, val green: Float, val blue: Float) {
    fun argb(alpha: Float = 1f): Int = Color.argb(
        (alpha.coerceIn(0f, 1f) * 255f).roundToInt(),
        (red.coerceIn(0f, 1f) * 255f).roundToInt(),
        (green.coerceIn(0f, 1f) * 255f).roundToInt(),
        (blue.coerceIn(0f, 1f) * 255f).roundToInt()
    )
}

/** 悬浮键位面板的配色，取自 macOS 版 `PanelTheme` 与 `KeyFacePalette`。 */
class KeymapPalette private constructor(
    val isDark: Boolean,
    val background: RgbColor,
    val backgroundEnd: RgbColor,
    val surface: RgbColor,
    val surfaceAlpha: Float,
    val surfaceRaised: RgbColor,
    val border: RgbColor,
    val borderAlpha: Float,
    val textPrimary: RgbColor,
    val textSecondary: RgbColor,
    val accent: RgbColor,
    val keyFill: RgbColor,
    val keyBorder: RgbColor,
    val keyBorderAlpha: Float,
    val cornerLetter: RgbColor,
    val initialPrimary: RgbColor,
    val finalPrimary: RgbColor
) {
    val surfaceArgb: Int get() = surface.argb(surfaceAlpha)
    val borderArgb: Int get() = border.argb(borderAlpha)
    val keyboardBorderArgb: Int get() = border.argb(0.09f)
    val keyBorderArgb: Int get() = keyBorder.argb(keyBorderAlpha)

    companion object {
        val light = KeymapPalette(
            isDark = false,
            background = RgbColor(0.949f, 0.965f, 0.980f),
            backgroundEnd = RgbColor(0.973f, 0.980f, 0.988f),
            surface = RgbColor(1f, 1f, 1f),
            surfaceAlpha = 0.82f * 0.52f,
            surfaceRaised = RgbColor(1f, 1f, 1f),
            border = RgbColor(0f, 0f, 0f),
            borderAlpha = 0.09f,
            textPrimary = RgbColor(0.105f, 0.157f, 0.200f),
            textSecondary = RgbColor(0.353f, 0.416f, 0.471f),
            accent = RgbColor(0.039f, 0.596f, 0.478f),
            keyFill = RgbColor(1f, 1f, 1f),
            keyBorder = RgbColor(0f, 0f, 0f),
            keyBorderAlpha = 0.12f,
            cornerLetter = RgbColor(0.30f, 0.36f, 0.43f),
            initialPrimary = RgbColor(0.02f, 0.36f, 0.72f),
            finalPrimary = RgbColor(0.60f, 0.32f, 0.0f)
        )

        val dark = KeymapPalette(
            isDark = true,
            background = RgbColor(0.055f, 0.078f, 0.106f),
            backgroundEnd = RgbColor(0.043f, 0.063f, 0.086f),
            surface = RgbColor(0.082f, 0.114f, 0.149f),
            surfaceAlpha = 0.52f,
            surfaceRaised = RgbColor(0.106f, 0.149f, 0.192f),
            border = RgbColor(1f, 1f, 1f),
            borderAlpha = 0.09f,
            textPrimary = RgbColor(0.910f, 0.941f, 0.965f),
            textSecondary = RgbColor(0.565f, 0.639f, 0.702f),
            accent = RgbColor(0.365f, 0.886f, 0.761f),
            keyFill = RgbColor(0.118f, 0.165f, 0.212f),
            keyBorder = RgbColor(1f, 1f, 1f),
            keyBorderAlpha = 0.10f,
            cornerLetter = RgbColor(0.74f, 0.80f, 0.86f),
            initialPrimary = RgbColor(0.431f, 0.722f, 1.0f),
            finalPrimary = RgbColor(1.0f, 0.722f, 0.420f)
        )

        fun forDark(isDark: Boolean): KeymapPalette = if (isDark) dark else light
    }
}
