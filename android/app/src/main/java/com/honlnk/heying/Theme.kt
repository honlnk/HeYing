package com.honlnk.heying

import android.content.Context
import android.content.res.Configuration

/** 读取系统深浅色模式。 */
object Theme {
    fun isDark(context: Context): Boolean {
        val mode = context.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK
        return mode == Configuration.UI_MODE_NIGHT_YES
    }

    fun palette(context: Context): KeymapPalette = KeymapPalette.forDark(isDark(context))
}
