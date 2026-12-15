package com.honlnk.heying

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.provider.Settings

/**
 * 透明入口路由：vivo 智慧侧边栏普通应用入口点击鹤影时直接显示悬浮面板并立刻 finish；
 * 桌面图标、其他入口或侧边栏未授权时，打开主页面 [HomeActivity]。
 *
 * 已授权的侧边栏入口不再出现任何引导页，保持「点一下立刻看到键位」的一键直达体验。
 */
class MainActivity : Activity() {

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        overridePendingTransition(0, 0)
        route()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        route()
    }

    private fun route() {
        val fromSidebar = LaunchSource.isSidebarReferrer(referrer?.toString())
        if (fromSidebar && Settings.canDrawOverlays(this)) {
            KeymapOverlayService.start(this)
            finish()
            return
        }
        val intent = Intent(this, HomeActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            putExtra(HomeActivity.EXTRA_FROM_SIDEBAR, fromSidebar)
        }
        startActivity(intent)
        finish()
    }
}
