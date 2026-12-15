package com.honlnk.heying

import java.util.concurrent.CopyOnWriteArraySet

/** 同进程内把按键高亮事件从无障碍服务送到悬浮面板服务。 */
object KeyHighlightBus {
    interface Listener {
        fun onHighlightLetters(letters: List<Char>)
    }

    private val listeners = CopyOnWriteArraySet<Listener>()

    fun register(listener: Listener) {
        listeners.add(listener)
    }

    fun unregister(listener: Listener) {
        listeners.remove(listener)
    }

    fun dispatch(letters: List<Char>) {
        if (letters.isEmpty() || listeners.isEmpty()) return
        for (listener in listeners) listener.onHighlightLetters(letters)
    }
}
