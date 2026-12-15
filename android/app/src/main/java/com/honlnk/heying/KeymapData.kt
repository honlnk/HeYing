package com.honlnk.heying

import android.content.res.AssetManager
import org.json.JSONObject

/** 单个字母键的双拼展示元数据，与 shared/flypy-keymap.json 一一对应。 */
data class FlypyKey(
    val letter: String,
    val initialLabel: String?,
    val initialLine: String?,
    val finalLabels: List<String>,
    val isZeroInitialStarter: Boolean
)

/** 跨端共享的小鹤双拼键位数据。 */
data class KeymapData(
    val version: Int,
    val syllables: List<String>,
    val rows: List<String>,
    val rowInsets: List<Float>,
    val keys: List<FlypyKey>
) {
    val keyByLetter: Map<String, FlypyKey> = keys.associateBy { it.letter }

    companion object {
        fun parse(json: String): KeymapData {
            val root = JSONObject(json)
            val rowsJson = root.getJSONArray("rows")
            val insetsJson = root.getJSONArray("rowInsets")
            val keysJson = root.getJSONArray("keys")
            val syllablesJson = root.getJSONArray("syllables")

            val keys = (0 until keysJson.length()).map { index ->
                val key = keysJson.getJSONObject(index)
                val finalsJson = key.getJSONArray("finalLabels")
                FlypyKey(
                    letter = key.getString("letter"),
                    initialLabel = key.optNullableString("initialLabel"),
                    initialLine = key.optNullableString("initialLine"),
                    finalLabels = (0 until finalsJson.length()).map { finalsJson.getString(it) },
                    isZeroInitialStarter = key.getBoolean("isZeroInitialStarter")
                )
            }

            return KeymapData(
                version = root.getInt("version"),
                syllables = (0 until syllablesJson.length()).map { syllablesJson.getString(it) },
                rows = (0 until rowsJson.length()).map { rowsJson.getString(it) },
                rowInsets = (0 until insetsJson.length()).map { insetsJson.getDouble(it).toFloat() },
                keys = keys
            )
        }

        private fun JSONObject.optNullableString(name: String): String? =
            if (isNull(name)) null else optString(name)
    }
}

/** 从 APK assets 读取共享键位数据。 */
object KeymapAssets {
    const val FILE_NAME = "flypy-keymap.json"

    fun load(assets: AssetManager): KeymapData {
        val text = assets.open(FILE_NAME).bufferedReader(Charsets.UTF_8).use { it.readText() }
        return KeymapData.parse(text)
    }
}
