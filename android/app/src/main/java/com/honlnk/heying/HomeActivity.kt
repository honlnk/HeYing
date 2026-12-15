package com.honlnk.heying

import android.app.Activity
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.widget.Button
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView

/**
 * 主页面：显示版本号、悬浮面板权限与无障碍按键高亮状态、使用说明与隐私边界。
 * 从桌面图标或非侧边栏入口进入；从侧边栏进入但未授权抬窗权限时也先到这里，
 * 授权完成返回后自动启动悬浮面板并 finish，回到之前的应用。
 */
class HomeActivity : Activity() {

    private var palette: KeymapPalette = KeymapPalette.light
    private var root: LinearLayout? = null
    private var wasGrantOverlayFlow = false
    private var fromSidebar = false
    private var receiverRegistered = false

    private val stateReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action == KeymapOverlayService.ACTION_STATE_CHANGED) refreshUi()
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        fromSidebar = intent.getBooleanExtra(EXTRA_FROM_SIDEBAR, false)
        @Suppress("DEPRECATION")
        window.statusBarColor = palette.background.argb()
        buildUi()
    }

    override fun onResume() {
        super.onResume()
        if (!receiverRegistered) {
            val filter = IntentFilter(KeymapOverlayService.ACTION_STATE_CHANGED)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                registerReceiver(stateReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
            } else {
                registerReceiver(stateReceiver, filter)
            }
            receiverRegistered = true
        }
        if (fromSidebar && Settings.canDrawOverlays(this)) {
            KeymapOverlayService.start(this)
            finish()
            return
        }
        if (wasGrantOverlayFlow && Settings.canDrawOverlays(this)) {
            wasGrantOverlayFlow = false
            KeymapOverlayService.start(this)
        }
        refreshUi()
    }

    override fun onPause() {
        super.onPause()
        if (receiverRegistered) {
            unregisterReceiver(stateReceiver)
            receiverRegistered = false
        }
    }

    override fun onConfigurationChanged(newConfig: android.content.res.Configuration) {
        super.onConfigurationChanged(newConfig)
        buildUi()
    }

    private fun buildUi() {
        palette = Theme.palette(this)
        @Suppress("DEPRECATION")
        window.statusBarColor = palette.background.argb()

        val scroll = ScrollView(this).apply {
            isFillViewport = true
            setBackgroundColor(palette.background.argb())
            clipToPadding = false
        }

        val column = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(20), dp(28), dp(20), dp(32))
        }

        column.addView(header())
        column.addView(overlayCard())
        column.addView(highlightCard())
        column.addView(usageCard())
        column.addView(aboutCard())

        scroll.addView(column)
        root = column
        setContentView(scroll)
    }

    private fun header(): View {
        val box = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(0, 0, 0, dp(20))
        }
        val icon = ImageView(this).apply {
            setImageResource(R.mipmap.ic_launcher)
            layoutParams = LinearLayout.LayoutParams(dp(48), dp(48))
        }
        box.addView(icon)

        val texts = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(14), 0, 0, 0)
        }
        texts.addView(text(getString(R.string.app_name), 22f, palette.textPrimary, medium = true))
        texts.addView(text(getString(R.string.home_subtitle), 13f, palette.textSecondary).apply {
            setPadding(0, dp(2), 0, 0)
        })
        texts.addView(text(versionLine(), 12f, palette.textSecondary).apply {
            setPadding(0, dp(4), 0, 0)
        })
        box.addView(texts)
        return box
    }

    private fun versionLine(): String {
        val packageInfo = packageManager.getPackageInfo(packageName, 0)
        @Suppress("DEPRECATION")
        val code = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            packageInfo.longVersionCode
        } else {
            packageInfo.versionCode.toLong()
        }
        return getString(R.string.home_version, packageInfo.versionName ?: "?", code)
    }

    private fun overlayCard(): View {
        val granted = Settings.canDrawOverlays(this)
        val card = card(getString(R.string.home_overlay_title))
        card.addView(statusRow(granted, getString(R.string.home_overlay_granted), getString(R.string.home_overlay_missing)))
        card.addView(body(getString(R.string.home_overlay_body)))

        val buttons = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            setPadding(0, dp(10), 0, 0)
        }
        if (granted) {
            buttons.addView(actionButton(
                getString(if (KeymapOverlayService.isRunning) R.string.home_overlay_showing else R.string.home_overlay_show),
                primary = true
            ) {
                KeymapOverlayService.start(this)
                refreshUi()
            })
            if (KeymapOverlayService.isRunning) {
                buttons.addView(spacer())
                buttons.addView(actionButton(getString(R.string.home_overlay_hide), primary = false) {
                    KeymapOverlayService.close(this)
                    refreshUi()
                })
            }
        } else {
            buttons.addView(actionButton(getString(R.string.home_overlay_grant_button), primary = true) {
                wasGrantOverlayFlow = true
                openOverlaySettings()
            })
        }
        if (granted) {
            card.addView(buttons)
            card.addView(secondaryLink(getString(R.string.home_overlay_settings_link)) {
                openOverlaySettings()
            })
        } else {
            card.addView(buttons)
        }
        return card
    }

    private fun highlightCard(): View {
        val enabled = KeyHighlightAccessibilityService.isEnabled(this)
        val card = card(getString(R.string.home_highlight_title))
        card.addView(statusRow(enabled, getString(R.string.home_highlight_enabled), getString(R.string.home_highlight_disabled)))
        card.addView(body(getString(R.string.home_highlight_body)))

        val buttons = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            setPadding(0, dp(10), 0, 0)
        }
        buttons.addView(actionButton(
            getString(if (enabled) R.string.home_highlight_settings else R.string.home_highlight_enable),
            primary = !enabled
        ) {
            openAccessibilitySettings()
        })
        buttons.addView(spacer())
        buttons.addView(actionButton(getString(R.string.home_app_info_button), primary = false) {
            openAppDetails()
        })
        card.addView(buttons)
        if (!enabled) {
            card.addView(body(getString(R.string.home_highlight_restricted_tip)))
        }
        return card
    }

    private fun usageCard(): View {
        val card = card(getString(R.string.home_usage_title))
        val items = listOf(
            getString(R.string.home_usage_sidebar),
            getString(R.string.home_usage_desktop),
            getString(R.string.home_usage_panel)
        )
        for (item in items) {
            val row = text("•  $item", 13f, palette.textSecondary).apply {
                setLineSpacing(dp(3).toFloat(), 1f)
                setPadding(0, dp(3), 0, dp(3))
            }
            card.addView(row)
        }
        return card
    }

    private fun aboutCard(): View {
        val card = card(getString(R.string.home_about_title))
        card.addView(body(getString(R.string.home_about_body)))
        card.addView(body(getString(R.string.home_about_privacy)))
        return card
    }

    private fun card(title: String): LinearLayout {
        val box = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(16), dp(14), dp(16), dp(14))
            background = GradientDrawable().apply {
                cornerRadius = dp(16).toFloat()
                setColor(palette.keyFill.argb())
                setStroke(dp(1), palette.keyBorderArgb)
            }
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { bottomMargin = dp(14) }
        }
        box.addView(text(title, 15f, palette.textPrimary, medium = true).apply {
            setPadding(0, 0, 0, dp(6))
        })
        return box
    }

    private fun statusRow(ok: Boolean, activeText: String, inactiveText: String): View {
        val dot = TextView(this).apply {
            text = if (ok) "●" else "○"
            setTextColor(if (ok) palette.accent.argb() else palette.textSecondary.argb())
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
            setPadding(0, 0, dp(6), 0)
        }
        val label = text(if (ok) activeText else inactiveText, 13f, if (ok) palette.accent else palette.textSecondary, medium = true)
        val row = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        row.addView(dot)
        row.addView(label)
        return row
    }

    private fun body(value: String): TextView = text(value, 13f, palette.textSecondary).apply {
        setLineSpacing(dp(3).toFloat(), 1f)
        setPadding(0, dp(4), 0, 0)
    }

    private fun actionButton(label: String, primary: Boolean, onClick: () -> Unit): Button {
        val dark = palette.isDark
        return Button(this).apply {
            text = label
            isAllCaps = false
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
            setTextColor(
                if (primary) {
                    if (dark) palette.background.argb() else palette.keyFill.argb()
                } else {
                    palette.textPrimary.argb()
                }
            )
            background = GradientDrawable().apply {
                cornerRadius = dp(20).toFloat()
                if (primary) {
                    setColor(palette.accent.argb())
                } else {
                    setColor(palette.keyFill.argb())
                    setStroke(dp(1), palette.keyBorderArgb)
                }
            }
            minHeight = 0
            minimumHeight = 0
            setPadding(dp(16), 0, dp(16), 0)
            layoutParams = LinearLayout.LayoutParams(
                0,
                dp(40),
                1f
            )
            setOnClickListener { onClick() }
        }
    }

    private fun spacer(): View = View(this).apply {
        layoutParams = LinearLayout.LayoutParams(dp(10), 1)
    }

    private fun secondaryLink(label: String, onClick: () -> Unit): TextView =
        text(label, 12f, palette.accent).apply {
            setPadding(0, dp(10), 0, 0)
            setOnClickListener { onClick() }
        }

    private fun text(value: String, sizeSp: Float, color: RgbColor, medium: Boolean = false): TextView =
        TextView(this).apply {
            text = value
            setTextSize(TypedValue.COMPLEX_UNIT_SP, sizeSp)
            setTextColor(color.argb())
            typeface = Typeface.create(
                if (medium) "sans-serif-medium" else "sans-serif",
                Typeface.NORMAL
            )
        }

    private fun refreshUi() {
        buildUi()
    }

    private fun openOverlaySettings() {
        val intent = Intent(
            Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
            Uri.parse("package:$packageName")
        )
        try {
            startActivity(intent)
        } catch (_: Exception) {
            openAppDetails()
        }
    }

    private fun openAccessibilitySettings() {
        try {
            startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
        } catch (_: Exception) {
            openAppDetails()
        }
    }

    private fun openAppDetails() {
        try {
            startActivity(
                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))
            )
        } catch (_: Exception) {
            // 个别系统没有应用详情页时忽略。
        }
    }

    private fun dp(value: Int): Int =
        (value * resources.displayMetrics.density + 0.5f).toInt()

    companion object {
        const val EXTRA_FROM_SIDEBAR = "from_sidebar"
    }
}
