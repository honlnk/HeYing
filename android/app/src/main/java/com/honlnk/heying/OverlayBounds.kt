package com.honlnk.heying

/** 屏幕可用区域（像素），纯数据类便于单测。 */
data class Bounds(val left: Int, val top: Int, val right: Int, val bottom: Int) {
    val width: Int get() = right - left
    val height: Int get() = bottom - top
}

/** 悬浮面板的默认居中与边界夹取逻辑。 */
object OverlayBounds {
    fun centered(bounds: Bounds, panelWidth: Int, panelHeight: Int): Pair<Int, Int> {
        val x = bounds.left + (bounds.width - panelWidth) / 2
        val y = bounds.top + (bounds.height - panelHeight) / 2
        return clamp(x, y, panelWidth, panelHeight, bounds)
    }

    fun clamp(x: Int, y: Int, panelWidth: Int, panelHeight: Int, bounds: Bounds): Pair<Int, Int> {
        val maxX = maxOf(bounds.left, bounds.right - panelWidth)
        val maxY = maxOf(bounds.top, bounds.bottom - panelHeight)
        return x.coerceIn(bounds.left, maxX) to y.coerceIn(bounds.top, maxY)
    }
}
