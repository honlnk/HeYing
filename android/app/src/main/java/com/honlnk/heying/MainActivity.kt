package com.honlnk.heying

import android.app.Activity
import android.content.Intent
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import kotlin.math.min

/**
 * 透明入口 Activity：侧边栏普通应用入口或桌面图标点击后立即进入。
 * 已授予悬浮窗权限时启动前台悬浮服务并立刻 finish；未授权时展示极简引导卡片。
 */
class MainActivity : Activity() {

    private var guideRoot: View? = null
    private var wasGrantedFlow = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        overridePendingTransition(0, 0)
        if (Settings.canDrawOverlays(this)) {
            launchOverlayAndFinish()
        } else {
            showGuide()
        }
    }

    override fun onResume() {
        super.onResume()
        if (guideRoot != null && Settings.canDrawOverlays(this)) {
            launchOverlayAndFinish()
            return
        }
        if (wasGrantedFlow && Settings.canDrawOverlays(this)) {
            launchOverlayAndFinish()
        }
    }

    override fun finish() {
        super.finish()
        overridePendingTransition(0, 0)
    }

    private fun launchOverlayAndFinish() {
        KeymapOverlayService.start(this)
        finish()
    }

    private fun showGuide() {
        val dark = Theme.isDark(this)
        val palette = KeymapPalette.forDark(dark)
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setBackgroundColor(palette.background.argb(0.96f))
            setPadding(dp(24), dp(24), dp(24), dp(24))
            isClickable = true
        }

        val card = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(dp(20), dp(22), dp(20), dp(18))
            background = GradientDrawable().apply {
                cornerRadius = dp(18).toFloat()
                setColor(palette.keyFill.argb())
            }
            val width = min(resources.displayMetrics.widthPixels - dp(48), dp(340))
            layoutParams = LinearLayout.LayoutParams(width, LinearLayout.LayoutParams.WRAP_CONTENT)
        }

        val icon = android.widget.ImageView(this).apply {
            setImageResource(R.mipmap.ic_launcher)
            layoutParams = LinearLayout.LayoutParams(dp(56), dp(56))
        }
        card.addView(icon)

        val title = TextView(this).apply {
            text = getString(R.string.guide_title)
            setTextColor(palette.textPrimary.argb())
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 17f)
            typeface = android.graphics.Typeface.create("sans-serif-medium", android.graphics.Typeface.NORMAL)
            gravity = Gravity.CENTER
            setPadding(0, dp(12), 0, 0)
        }
        card.addView(title)

        val body = TextView(this).apply {
            text = getString(R.string.guide_body)
            setTextColor(palette.textSecondary.argb())
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
            gravity = Gravity.CENTER
            setLineSpacing(dp(3).toFloat(), 1f)
            setPadding(0, dp(8), 0, dp(16))
        }
        card.addView(body)

        val grant = Button(this).apply {
            text = getString(R.string.guide_grant)
            isAllCaps = false
            setTextColor(if (dark) Color.BLACK else Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f)
            background = GradientDrawable().apply {
                cornerRadius = dp(22).toFloat()
                setColor(palette.accent.argb())
            }
            layoutParams = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dp(44))
            setOnClickListener { openOverlaySettings() }
        }
        card.addView(grant)

        val close = TextView(this).apply {
            text = getString(R.string.guide_close)
            setTextColor(palette.textSecondary.argb())
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
            gravity = Gravity.CENTER
            setPadding(0, dp(12), 0, 0)
            setOnClickListener { finish() }
        }
        card.addView(close)

        root.addView(card)
        guideRoot = root
        setContentView(root)
    }

    private fun openOverlaySettings() {
        wasGrantedFlow = true
        val intent = Intent(
            Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
            Uri.parse("package:$packageName")
        ).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        try {
            startActivity(intent)
        } catch (_: Exception) {
            // 个别系统没有该设置页时退回应用详情页。
            try {
                startActivity(
                    Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                )
            } catch (_: Exception) {
                // 忽略：停留引导页，用户可手动前往系统设置授权。
            }
        }
    }

    private fun dp(value: Int): Int =
        (value * resources.displayMetrics.density + 0.5f).toInt()
}
