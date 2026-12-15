package com.honlnk.heying

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class KeymapDataTest {
    private val data: KeymapData by lazy {
        val stream = javaClass.classLoader!!.getResourceAsStream("flypy-keymap.json")
            ?: error("测试资源缺少 flypy-keymap.json")
        val text = stream.bufferedReader(Charsets.UTF_8).use { it.readText() }
        KeymapData.parse(text)
    }

    @Test
    fun parsesSharedKeymapFile() {
        assertEquals(1, data.version)
        assertEquals(26, data.keys.size)
        assertEquals(411, data.syllables.size)
        assertEquals(listOf("qwertyuiop", "asdfghjkl", "zxcvbnm"), data.rows)
        assertEquals(listOf(0f, 0.25f, 0.75f), data.rowInsets)
    }

    @Test
    fun keyMetadataMatchesFlypyRules() {
        val v = data.keyByLetter.getValue("v")
        assertEquals("zh", v.initialLabel)
        assertEquals("zh", v.initialLine)
        assertEquals(listOf("ui", "ü"), v.finalLabels)

        val i = data.keyByLetter.getValue("i")
        assertEquals("ch", i.initialLine)

        val u = data.keyByLetter.getValue("u")
        assertEquals("sh", u.initialLine)

        val a = data.keyByLetter.getValue("a")
        assertNull(a.initialLabel)
        assertEquals("a", a.initialLine)
        assertTrue(a.isZeroInitialStarter)

        val b = data.keyByLetter.getValue("b")
        assertNull(b.initialLine)
        assertEquals(listOf("in"), b.finalLabels)

        val r = data.keyByLetter.getValue("r")
        assertEquals(listOf("uan"), r.finalLabels)
    }

    @Test
    fun everyRowLetterHasMetadata() {
        for (row in data.rows) {
            for (letter in row) {
                assertNotNull("缺少字母 $letter 的键位元数据", data.keyByLetter[letter.toString()])
            }
        }
    }
}
