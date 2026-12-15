package com.honlnk.heying

/**
 * 从无障碍 `TYPE_VIEW_TEXT_CHANGED` 事件的新旧文本中提取本次新插入的字母（纯 Kotlin，便于 JVM 单测）。
 * 只关心 ASCII 字母（转小写），不做双拼解码、不保留任何文本内容。
 */
object KeyHighlightExtractor {
    /** 单次事件最多取末尾 3 个字母，防止粘贴或整词提交造成整盘全亮。 */
    const val MAX_LETTERS_PER_EVENT = 3

    fun extractAddedLetters(before: CharSequence?, after: CharSequence?): List<Char> {
        val old = before?.toString() ?: ""
        val new = after?.toString() ?: ""
        if (new.isEmpty() || new.length < old.length) return emptyList()

        // 先求公共前缀，再在剩余部分求公共后缀（避免前后缀重叠重复计入）。
        var prefix = 0
        val maxPrefix = minOf(old.length, new.length)
        while (prefix < maxPrefix && old[prefix] == new[prefix]) prefix++

        var suffix = 0
        val maxSuffix = minOf(old.length - prefix, new.length - prefix)
        while (suffix < maxSuffix &&
            old[old.length - 1 - suffix] == new[new.length - 1 - suffix]
        ) {
            suffix++
        }

        val start = prefix
        val end = new.length - suffix
        if (end <= start) return emptyList()

        val inserted = new.substring(start, end)
        val letters = ArrayList<Char>(inserted.length)
        for (ch in inserted) {
            val lower = ch.lowercaseChar()
            if (lower in 'a'..'z') letters.add(lower)
        }
        return if (letters.size > MAX_LETTERS_PER_EVENT) {
            letters.takeLast(MAX_LETTERS_PER_EVENT)
        } else {
            letters
        }
    }
}
