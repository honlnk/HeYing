package com.honlnk.heying

/**
 * 按键高亮与余晖状态（纯 Kotlin，便于 JVM 单测）。
 * 收到一个新输入的字母时立即全亮 [holdMs]，之后在 [fadeMs] 内线性消退到 0。
 * 与 macOS `KeyHighlightState` 的「按住全亮 + 松开线性消退」节奏一致，
 * 只是 Android 侧以文本变化事件代替按键抬起事件，因此用固定保持时长模拟按住阶段。
 */
class KeyHighlightState(
    private val holdMs: Long = DEFAULT_HOLD_MS,
    private val fadeMs: Long = DEFAULT_FADE_MS
) {
    private val hits = HashMap<Char, Long>()

    /** 记录一个字母在这次时间点被输入，重新开始它的全亮 + 余晖周期。 */
    fun hit(letter: Char, timeMs: Long) {
        if (letter !in 'a'..'z') return
        hits[letter] = timeMs
    }

    /** 指定字母在 [timeMs] 的高亮强度，取值 0...1。 */
    fun intensity(letter: Char, timeMs: Long): Float {
        val start = hits[letter] ?: return 0f
        val elapsed = timeMs - start
        if (elapsed <= holdMs) return 1f
        if (fadeMs <= 0L) return 0f
        val fadeElapsed = elapsed - holdMs
        if (fadeElapsed >= fadeMs) return 0f
        return 1f - fadeElapsed.toFloat() / fadeMs.toFloat()
    }

    /** 移除已经完全消退的字母记录。 */
    fun prune(timeMs: Long) {
        val iterator = hits.entries.iterator()
        while (iterator.hasNext()) {
            val entry = iterator.next()
            if (intensity(entry.key, timeMs) <= 0f) iterator.remove()
        }
    }

    fun isEmpty(): Boolean = hits.isEmpty()

    fun clear() = hits.clear()

    companion object {
        const val DEFAULT_HOLD_MS = 140L
        const val DEFAULT_FADE_MS = 500L
    }
}
