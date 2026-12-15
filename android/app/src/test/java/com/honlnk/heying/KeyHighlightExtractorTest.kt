package com.honlnk.heying

import org.junit.Assert.assertEquals
import org.junit.Test

class KeyHighlightExtractorTest {
    @Test
    fun singleLetterInsertedAtEnd() {
        assertEquals(listOf('n'), KeyHighlightExtractor.extractAddedLetters("", "n"))
        assertEquals(listOf('i'), KeyHighlightExtractor.extractAddedLetters("n", "ni"))
    }

    @Test
    fun upperCaseIsNormalizedToLowerCase() {
        assertEquals(listOf('q', 'w'), KeyHighlightExtractor.extractAddedLetters("", "QW"))
    }

    @Test
    fun commitOfChineseCharacterAfterPinyinAddsNothing() {
        // 拼音组合串 "ni" 选词上屏成 "你"：长度未增加且无新增 ASCII 字母
        assertEquals(emptyList<Char>(), KeyHighlightExtractor.extractAddedLetters("ni", "你"))
    }

    @Test
    fun commitThatReplacesPinyinWithChineseAddsNothing() {
        assertEquals(emptyList<Char>(), KeyHighlightExtractor.extractAddedLetters("nihao", "你好"))
    }

    @Test
    fun deletionAddsNothing() {
        assertEquals(emptyList<Char>(), KeyHighlightExtractor.extractAddedLetters("nihao", "niha"))
        assertEquals(emptyList<Char>(), KeyHighlightExtractor.extractAddedLetters("abc", ""))
    }

    @Test
    fun insertionInMiddleExtractsOnlyNewPart() {
        assertEquals(listOf('x'), KeyHighlightExtractor.extractAddedLetters("ab", "axb"))
    }

    @Test
    fun nonAsciiAndSymbolsAreFilteredOut() {
        assertEquals(listOf('a', 'b'), KeyHighlightExtractor.extractAddedLetters("", "a,b!"))
        assertEquals(emptyList<Char>(), KeyHighlightExtractor.extractAddedLetters("", "，。！"))
    }

    @Test
    fun longInsertIsCappedToLastThreeLetters() {
        assertEquals(listOf('d', 'e', 'f'), KeyHighlightExtractor.extractAddedLetters("", "abcdef"))
    }

    @Test
    fun emptyBeforeTextIsHandled() {
        assertEquals(listOf('h', 'e'), KeyHighlightExtractor.extractAddedLetters(null, "he"))
        assertEquals(emptyList<Char>(), KeyHighlightExtractor.extractAddedLetters(null, null))
    }
}
