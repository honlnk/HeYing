package com.honlnk.heying

/** 入口来源判定：区分 vivo 智慧侧边栏与桌面 / 其他入口（纯 Kotlin，便于 JVM 单测）。 */
object LaunchSource {
    const val SMART_MULTIWINDOW_REFERRER = "android-app://com.vivo.smartmultiwindow"
    const val UPSLIDE_REFERRER = "android-app://com.vivo.upslide"

    /**
     * 2026-12-15 真机实测：vivo 智慧侧边栏（开启小窗模式）点击普通应用时，
     * 由 com.vivo.smartmultiwindow 拉起，getReferrer() 返回
     * android-app://com.vivo.smartmultiwindow；全屏路径由 com.vivo.upslide 拉起。
     * 桌面图标则由 com.bbk.launcher2 拉起，可据此区分。
     */
    fun isSidebarReferrer(referrer: String?): Boolean {
        val normalized = referrer?.trim()?.lowercase() ?: return false
        return normalized == SMART_MULTIWINDOW_REFERRER || normalized == UPSLIDE_REFERRER
    }
}
