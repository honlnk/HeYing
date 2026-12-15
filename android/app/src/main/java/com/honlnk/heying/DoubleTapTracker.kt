package com.honlnk.heying

import kotlin.math.abs

/**
 * 双击识别（纯 Kotlin，便于 JVM 单测）。
 * 两次点击的抬起时间差不超过 [timeoutMs]，且两次位置在 [slop] 像素以内，判定为双击。
 */
class DoubleTapTracker(
    private val timeoutMs: Long,
    private val slop: Float
) {
    private var lastUpTime = 0L
    private var lastX = 0f
    private var lastY = 0f
    private var valid = false

    /** 记录一次点击抬起；若与上一次点击构成双击返回 true 并清空状态，否则记为新的待配对点击。 */
    fun onTap(upTimeMs: Long, x: Float, y: Float): Boolean {
        val isDouble = valid &&
            upTimeMs - lastUpTime in 0..timeoutMs &&
            abs(x - lastX) <= slop &&
            abs(y - lastY) <= slop
        if (isDouble) {
            reset()
            return true
        }
        lastUpTime = upTimeMs
        lastX = x
        lastY = y
        valid = true
        return false
    }

    /** 发生拖动/取消等非点击手势时调用，打断双击配对。 */
    fun reset() {
        valid = false
    }
}
