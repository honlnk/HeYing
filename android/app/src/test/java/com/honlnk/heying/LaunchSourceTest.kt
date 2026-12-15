package com.honlnk.heying

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class LaunchSourceTest {
    @Test
    fun vivoSidebarReferrerIsRecognized() {
        assertTrue(LaunchSource.isSidebarReferrer("android-app://com.vivo.smartmultiwindow"))
        assertTrue(LaunchSource.isSidebarReferrer("android-app://com.vivo.upslide"))
    }

    @Test
    fun desktopLauncherIsNotSidebar() {
        assertFalse(LaunchSource.isSidebarReferrer("android-app://com.bbk.launcher2"))
        assertFalse(LaunchSource.isSidebarReferrer("android-app://com.android.shell"))
    }

    @Test
    fun nullAndBlankAreNotSidebar() {
        assertFalse(LaunchSource.isSidebarReferrer(null))
        assertFalse(LaunchSource.isSidebarReferrer(""))
        assertFalse(LaunchSource.isSidebarReferrer("   "))
    }

    @Test
    fun lookalikePackageNameIsNotSidebar() {
        assertFalse(LaunchSource.isSidebarReferrer("android-app://com.vivo.smartmultiwindow.fake"))
        assertFalse(LaunchSource.isSidebarReferrer("com.vivo.smartmultiwindow"))
    }
}
