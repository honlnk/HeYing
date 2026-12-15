package com.honlnk.heying

import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.res.Configuration
import android.graphics.PixelFormat
import android.graphics.Rect
import android.os.Build
import android.os.IBinder
import android.provider.Settings
import android.view.Choreographer
import android.view.Gravity
import android.view.WindowManager

/**
 * 承载悬浮键位面板的前台服务。
 * 面板使用公开的 TYPE_APPLICATION_OVERLAY 窗口，不抢焦点；关闭时移除窗口并停止服务。
 */
class KeymapOverlayService : Service(), KeymapPanelCallbacks, KeyHighlightBus.Listener {

    private lateinit var windowManager: WindowManager
    private lateinit var data: KeymapData
    private var panelView: KeymapPanelView? = null
    private var layoutParams: WindowManager.LayoutParams? = null
    private var currentPalette: KeymapPalette? = null
    private var currentScale: Float = 1f

    private var panelX = 0
    private var panelY = 0
    private var hasPosition = false
    private var availableBounds = Bounds(0, 0, 1, 1)

    private lateinit var choreographer: Choreographer
    private var dragStartWindowX = 0
    private var dragStartWindowY = 0
    private var dragStartRawX = 0f
    private var dragStartRawY = 0f
    private var pendingRawX: Float? = null
    private var pendingRawY: Float? = null
    private var frameScheduled = false

    private val frameCallback = Choreographer.FrameCallback {
        frameScheduled = false
        applyPendingDrag()
    }

    override fun onCreate() {
        super.onCreate()
        windowManager = getSystemService(WINDOW_SERVICE) as WindowManager
        choreographer = Choreographer.getInstance()
        data = KeymapAssets.load(assets)
        KeyHighlightBus.register(this)
        startForegroundCompat()
        showPanelIfNeeded()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_CLOSE) {
            closePanel()
            return START_NOT_STICKY
        }
        showPanelIfNeeded()
        return START_NOT_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        // 深浅色或旋转变化：重建面板，保留本次运行内记住的位置并按新边界夹取。
        removePanelView()
        showPanelIfNeeded()
    }

    override fun onDestroy() {
        KeyHighlightBus.unregister(this)
        removePanelView()
        isRunning = false
        notifyStateChanged()
        super.onDestroy()
    }

    private fun notifyStateChanged() {
        try {
            sendBroadcast(Intent(ACTION_STATE_CHANGED).setPackage(packageName))
        } catch (_: Exception) {
            // 状态刷新广播失败不影响面板。
        }
    }

    override fun onHighlightLetters(letters: List<Char>) {
        panelView?.highlightLetters(letters)
    }

    private fun showPanelIfNeeded() {
        if (!Settings.canDrawOverlays(this)) {
            stopSelf()
            return
        }
        val palette = Theme.palette(this)
        val bounds = currentDisplayBounds()
        availableBounds = bounds
        val scale = KeymapLayout.computeScale(bounds.width, resources.displayMetrics.density)
        if (panelView != null && palette == currentPalette && scale == currentScale) {
            return
        }
        removePanelView()

        val layout = KeymapLayout(scale, resources.displayMetrics.density, data.rows, data.rowInsets)
        val view = KeymapPanelView(this, data, layout, palette, this)
        val params = WindowManager.LayoutParams(
            layout.panelWidthPx,
            layout.panelHeightPx,
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or
                WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS or
                WindowManager.LayoutParams.FLAG_HARDWARE_ACCELERATED,
            PixelFormat.TRANSLUCENT
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
            }
        }

        if (hasPosition) {
            val (x, y) = OverlayBounds.clamp(
                panelX, panelY, layout.panelWidthPx, layout.panelHeightPx, bounds
            )
            panelX = x
            panelY = y
        } else {
            val (x, y) = OverlayBounds.centered(bounds, layout.panelWidthPx, layout.panelHeightPx)
            panelX = x
            panelY = y
            hasPosition = true
        }
        params.x = panelX
        params.y = panelY

        try {
            windowManager.addView(view, params)
        } catch (_: Exception) {
            // 系统拒绝添加（如权限刚被撤销）时安静退出，不影响前台应用。
            stopSelf()
            return
        }
        panelView = view
        layoutParams = params
        currentPalette = palette
        currentScale = scale
        isRunning = true
        notifyStateChanged()
    }

    private fun removePanelView() {
        cancelPendingDrag()
        panelView?.let { view ->
            try {
                windowManager.removeView(view)
            } catch (_: Exception) {
                // 视图可能已被系统移除。
            }
        }
        panelView = null
        layoutParams = null
    }

    override fun onRequestClose() {
        closePanel()
    }

    private fun closePanel() {
        removePanelView()
        stopForegroundCompat()
        stopSelf()
    }

    override fun onDragStart(rawX: Float, rawY: Float) {
        val params = layoutParams ?: return
        // 起拖时刷新一次可用边界，拖动过程中不再逐帧查询系统服务。
        availableBounds = currentDisplayBounds()
        dragStartWindowX = params.x
        dragStartWindowY = params.y
        dragStartRawX = rawX
        dragStartRawY = rawY
        pendingRawX = null
        pendingRawY = null
    }

    override fun onDragTo(rawX: Float, rawY: Float) {
        if (layoutParams == null) return
        pendingRawX = rawX
        pendingRawY = rawY
        // 按显示帧节流：触摸采样率高于刷新率时，每帧只向 WindowManager 提交一次位置。
        if (!frameScheduled) {
            frameScheduled = true
            choreographer.postFrameCallback(frameCallback)
        }
    }

    override fun onDragEnd() {
        // 抬手/取消时立即落位，避免最后一帧位置丢失。
        if (frameScheduled) {
            choreographer.removeFrameCallback(frameCallback)
            frameScheduled = false
        }
        applyPendingDrag()
    }

    private fun applyPendingDrag() {
        val params = layoutParams ?: return
        val view = panelView ?: return
        val rawX = pendingRawX ?: return
        val rawY = pendingRawY ?: return
        pendingRawX = null
        pendingRawY = null
        // 以起拖时的窗口位置 + 手指绝对屏幕坐标位移计算目标位置，避免逐帧取整误差与坐标回流。
        val (x, y) = OverlayBounds.draggedPosition(
            dragStartWindowX, dragStartWindowY, dragStartRawX, dragStartRawY, rawX, rawY,
            view.layout.panelWidthPx, view.layout.panelHeightPx, availableBounds
        )
        if (x == params.x && y == params.y) return
        params.x = x
        params.y = y
        panelX = x
        panelY = y
        try {
            windowManager.updateViewLayout(view, params)
        } catch (_: Exception) {
            // 布局更新失败时保持现状。
        }
    }

    private fun cancelPendingDrag() {
        pendingRawX = null
        pendingRawY = null
        if (frameScheduled && ::choreographer.isInitialized) {
            choreographer.removeFrameCallback(frameCallback)
        }
        frameScheduled = false
    }

    /** 当前可用显示区域（扣除系统栏与刘海安全区）。 */
    private fun currentDisplayBounds(): Bounds {
        val windowMetrics = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val wm = windowManager.currentWindowMetrics
            val insets = wm.windowInsets.getInsets(
                android.view.WindowInsets.Type.systemBars() or
                    android.view.WindowInsets.Type.displayCutout() or
                    android.view.WindowInsets.Type.ime()
            )
            Rect(insets.left, insets.top, wm.bounds.width() - insets.right, wm.bounds.height() - insets.bottom)
        } else {
            val rect = Rect()
            @Suppress("DEPRECATION")
            windowManager.defaultDisplay.getRectSize(rect)
            val statusBarHeight = resources.getIdentifier("status_bar_height", "dimen", "android")
                .let { if (it > 0) resources.getDimensionPixelSize(it) else 0 }
            val navBarHeight = resources.getIdentifier("navigation_bar_height", "dimen", "android")
                .let { if (it > 0) resources.getDimensionPixelSize(it) else 0 }
            Rect(0, statusBarHeight, rect.width(), rect.height() - navBarHeight)
        }
        return Bounds(0, windowMetrics.top, windowMetrics.width(), windowMetrics.height())
    }

    private fun startForegroundCompat() {
        val manager = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                getString(R.string.notification_channel_name),
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                setShowBadge(false)
                enableVibration(false)
                setSound(null, null)
            }
            manager.createNotificationChannel(channel)
        }

        val closeIntent = Intent(this, KeymapOverlayService::class.java).apply {
            action = ACTION_CLOSE
        }
        val closePending = PendingIntent.getService(
            this,
            1,
            closeIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val notification = builder
            .setSmallIcon(R.drawable.ic_stat_heying)
            .setContentTitle(getString(R.string.notification_title))
            .setContentText(getString(R.string.notification_text))
            .setOngoing(true)
            .addAction(
                Notification.Action.Builder(
                    null,
                    getString(R.string.notification_action_close),
                    closePending
                ).build()
            )
            .build()

        startForeground(NOTIFICATION_ID, notification)
    }

    private fun stopForegroundCompat() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
    }

    companion object {
        const val ACTION_CLOSE = "com.honlnk.heying.action.CLOSE"
        const val ACTION_STATE_CHANGED = "com.honlnk.heying.action.STATE_CHANGED"
        private const val CHANNEL_ID = "keymap_overlay"
        private const val NOTIFICATION_ID = 1001

        @Volatile
        var isRunning: Boolean = false
            private set

        fun start(context: android.content.Context) {
            val intent = Intent(context, KeymapOverlayService::class.java)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        fun close(context: android.content.Context) {
            val intent = Intent(context, KeymapOverlayService::class.java).apply {
                action = ACTION_CLOSE
            }
            context.startService(intent)
        }
    }
}
