package com.honlnk.heying

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.os.SystemClock
import android.view.Choreographer
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import android.view.ViewGroup
import kotlin.math.abs

/** 触摸结果：主界面据此触发关闭或拖动窗口。拖动坐标一律用屏幕坐标（rawX/rawY），避免窗口移动后本地坐标回流造成抖动。 */
interface KeymapPanelCallbacks {
    fun onRequestClose()
    fun onDragStart(rawX: Float, rawY: Float)
    fun onDragTo(rawX: Float, rawY: Float)
    fun onDragEnd()
}

/**
 * 悬浮键位面板本体：背景、键盘底板与 26 个键面全部在此自绘。
 * 只读展示，不接收任何输入内容；单击无动作，双击面板任意位置关闭，按住拖动移动面板。
 */
@SuppressLint("ViewConstructor")
class KeymapPanelView(
    context: Context,
    private val data: KeymapData,
    val layout: KeymapLayout,
    val palette: KeymapPalette,
    private val callbacks: KeymapPanelCallbacks
) : View(context) {

    private val density = resources.displayMetrics.density
    private val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.FILL }
    private val strokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE }
    private val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { textAlign = Paint.Align.CENTER }
    private val leftTextPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { textAlign = Paint.Align.LEFT }
    private val rightTextPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { textAlign = Paint.Align.RIGHT }
    private val rect = RectF()

    private val panelBorder = palette.borderArgb
    private val keyboardFill = palette.surfaceArgb
    private val keyboardBorder = palette.keyboardBorderArgb
    private val keyFill = palette.keyFill.argb()
    private val keyBorder = palette.keyBorderArgb

    private val cornerPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = palette.cornerLetter.argb()
        textSize = layout.cornerLetterSize
        typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
        textAlign = Paint.Align.LEFT
    }
    private val initialPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = palette.initialPrimary.argb()
        textSize = layout.initialLineSize
        typeface = Typeface.create(Typeface.MONOSPACE, Typeface.NORMAL)
        textAlign = Paint.Align.RIGHT
    }
    private val finalPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = palette.finalPrimary.argb()
        typeface = Typeface.create(Typeface.MONOSPACE, Typeface.NORMAL)
        textAlign = Paint.Align.CENTER
    }

    private val highlightState = KeyHighlightState()
    private val highlightFillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.FILL }
    private val highlightStrokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE }
    private var highlightFrameScheduled = false
    private val highlightFrameCallback = Choreographer.FrameCallback {
        highlightFrameScheduled = false
        val now = SystemClock.uptimeMillis()
        highlightState.prune(now)
        invalidate()
        if (!highlightState.isEmpty()) scheduleHighlightFrame()
    }

    private val touchSlop = ViewConfiguration.get(context).scaledTouchSlop
    private val doubleTapTracker = DoubleTapTracker(
        ViewConfiguration.getDoubleTapTimeout().toLong(),
        ViewConfiguration.get(context).scaledDoubleTapSlop.toFloat()
    )
    private var activePointerId = MotionEvent.INVALID_POINTER_ID
    private var downRawX = 0f
    private var downRawY = 0f
    private var dragging = false

    init {
        setWillNotDraw(false)
        isClickable = true
        contentDescription = context.getString(R.string.panel_content_description)
        layoutParams = ViewGroup.LayoutParams(layout.panelWidthPx, layout.panelHeightPx)
    }

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        setMeasuredDimension(layout.panelWidthPx, layout.panelHeightPx)
    }

    override fun onDraw(canvas: Canvas) {
        val now = SystemClock.uptimeMillis()
        drawPanelBackground(canvas)
        drawKeyboard(canvas, now)
    }

    /** 由悬浮服务转发无障碍事件中新增的字母：高亮对应键面并驱动余晖消退动画。 */
    fun highlightLetters(letters: List<Char>) {
        if (letters.isEmpty()) return
        val now = SystemClock.uptimeMillis()
        for (letter in letters) highlightState.hit(letter, now)
        invalidate()
        scheduleHighlightFrame()
    }

    private fun scheduleHighlightFrame() {
        if (highlightFrameScheduled) return
        highlightFrameScheduled = true
        Choreographer.getInstance().postFrameCallback(highlightFrameCallback)
    }

    override fun onDetachedFromWindow() {
        if (highlightFrameScheduled) {
            Choreographer.getInstance().removeFrameCallback(highlightFrameCallback)
            highlightFrameScheduled = false
        }
        super.onDetachedFromWindow()
    }

    private fun drawPanelBackground(canvas: Canvas) {
        roundRect(0f, 0f, layout.panelWidth, layout.panelHeight, layout.cornerRadius)
        fillPaint.shader = LinearGradient(
            0f, 0f, layout.panelWidth, layout.panelHeight,
            palette.background.argb(), palette.backgroundEnd.argb(),
            Shader.TileMode.CLAMP
        )
        canvas.drawRoundRect(rect, layout.cornerRadius, layout.cornerRadius, fillPaint)
        fillPaint.shader = null

        strokePaint.color = panelBorder
        strokePaint.strokeWidth = 0.8f * density
        canvas.drawRoundRect(rect, layout.cornerRadius, layout.cornerRadius, strokePaint)
    }

    private fun drawKeyboard(canvas: Canvas, now: Long) {
        val keyboard = layout.keyboardRect()
        roundRect(keyboard.left, keyboard.top, keyboard.right, keyboard.bottom, layout.cornerRadius)
        fillPaint.color = keyboardFill
        canvas.drawRoundRect(rect, layout.cornerRadius, layout.cornerRadius, fillPaint)
        strokePaint.color = keyboardBorder
        strokePaint.strokeWidth = 0.7f * density
        canvas.drawRoundRect(rect, layout.cornerRadius, layout.cornerRadius, strokePaint)

        for (row in data.rows.indices) {
            val letters = data.rows[row]
            for (column in letters.indices) {
                val key = data.keyByLetter[letters[column].toString()] ?: continue
                val intensity = highlightState.intensity(letters[column], now)
                drawKey(canvas, key, layout.keyRect(row, column), intensity)
            }
        }
    }

    private fun drawKey(canvas: Canvas, key: FlypyKey, keyRect: KeyRect, intensity: Float) {
        val accent = palette.accent.argb()
        // 光晕：高亮时向键面外扩散一圈淡 accent（对应 macOS KeySurface 的 shadow）。
        if (intensity > 0f) {
            val glowOutset = 3f * density
            roundRect(
                keyRect.left - glowOutset, keyRect.top - glowOutset,
                keyRect.right + glowOutset, keyRect.bottom + glowOutset,
                layout.keyCornerRadius + glowOutset
            )
            highlightFillPaint.color = palette.accent.argb(0.22f * intensity)
            canvas.drawRoundRect(rect, layout.keyCornerRadius + glowOutset, layout.keyCornerRadius + glowOutset, highlightFillPaint)
        }

        roundRect(keyRect.left, keyRect.top, keyRect.right, keyRect.bottom, layout.keyCornerRadius)
        fillPaint.color = keyFill
        canvas.drawRoundRect(rect, layout.keyCornerRadius, layout.keyCornerRadius, fillPaint)
        if (intensity > 0f) {
            // 高亮填充上限与 macOS 一致（0.15），保证键面文字对比度。
            highlightFillPaint.color = palette.accent.argb(MAX_HIGHLIGHT_FILL_OPACITY * intensity)
            canvas.drawRoundRect(rect, layout.keyCornerRadius, layout.keyCornerRadius, highlightFillPaint)
        }
        strokePaint.color = keyBorder
        strokePaint.strokeWidth = 0.6f * density
        canvas.drawRoundRect(rect, layout.keyCornerRadius, layout.keyCornerRadius, strokePaint)
        if (intensity > 0f) {
            highlightStrokePaint.color = palette.accent.argb(0.45f + 0.55f * intensity)
            highlightStrokePaint.strokeWidth = (1f + 0.8f * intensity) * density
            canvas.drawRoundRect(rect, layout.keyCornerRadius, layout.keyCornerRadius, highlightStrokePaint)
        }

        val innerLeft = keyRect.left + layout.horizontalPadding
        val innerRight = keyRect.right - layout.horizontalPadding
        val innerTop = keyRect.top + layout.verticalPadding

        // 角标小字母：左上角，底边对齐角标带。
        cornerPaint.textSize = layout.cornerLetterSize
        val cornerBaseline = innerTop + layout.cornerBandHeight - cornerPaint.descent()
        canvas.drawText(key.letter.uppercase(), innerLeft, cornerBaseline, cornerPaint)

        // 声母行：右上角（仅 zh/ch/sh 与零声母起始键 a/e/o）。
        val initialLine = key.initialLine
        if (initialLine != null) {
            initialPaint.textSize = layout.initialLineSize
            val initialBaseline = innerTop + layout.cornerBandHeight - initialPaint.descent()
            canvas.drawText(initialLine, innerRight, initialBaseline, initialPaint)
        }

        // 韵母标注：居中；单韵母一行，多韵母逐行堆叠。
        val finals = key.finalLabels
        if (finals.isNotEmpty()) {
            val fontSize = if (finals.size > 1) layout.doubleFinalSize else layout.singleFinalSize
            finalPaint.textSize = fontSize
            val blockHeight = fontSize * finals.size + layout.lineSpacing * (finals.size - 1)
            val legendTop = innerTop + layout.cornerBandHeight
            val legendHeight = (keyRect.bottom - layout.verticalPadding) - legendTop
            val blockTop = legendTop + (legendHeight - blockHeight) / 2f
            val centerX = (keyRect.left + keyRect.right) / 2f
            for (index in finals.indices) {
                val lineBoxTop = blockTop + index * (fontSize + layout.lineSpacing)
                val baseline = lineBoxTop - finalPaint.ascent() +
                    (fontSize - (finalPaint.descent() - finalPaint.ascent())) / 2f
                canvas.drawText(finals[index], centerX, baseline, finalPaint)
            }
        }
    }

    private fun roundRect(left: Float, top: Float, right: Float, bottom: Float, radius: Float) {
        rect.set(left, top, right, bottom)
    }

    @SuppressLint("ClickableViewAccessibility")
    override fun onTouchEvent(event: MotionEvent): Boolean {
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                activePointerId = event.getPointerId(0)
                downRawX = event.rawX
                downRawY = event.rawY
                dragging = false
                return true
            }
            MotionEvent.ACTION_POINTER_UP -> {
                // 拖动中的主指针抬起时结束拖动，避免后续事件切换到其他手指导致跳变。
                if (event.getPointerId(event.actionIndex) == activePointerId) {
                    if (dragging) callbacks.onDragEnd()
                    resetGesture()
                }
                return true
            }
            MotionEvent.ACTION_MOVE -> {
                if (dragging) {
                    callbacks.onDragTo(event.rawX, event.rawY)
                    return true
                }
                if (activePointerId != MotionEvent.INVALID_POINTER_ID) {
                    val rawDx = event.rawX - downRawX
                    val rawDy = event.rawY - downRawY
                    if (abs(rawDx) > touchSlop || abs(rawDy) > touchSlop) {
                        dragging = true
                        doubleTapTracker.reset()
                        // 以越过 touch slop 时的手指位置为拖动锚点，避免面板起拖时跳一格。
                        callbacks.onDragStart(event.rawX, event.rawY)
                        callbacks.onDragTo(event.rawX, event.rawY)
                    }
                }
                return true
            }
            MotionEvent.ACTION_UP -> {
                if (dragging) {
                    callbacks.onDragTo(event.rawX, event.rawY)
                    callbacks.onDragEnd()
                    resetGesture()
                    return true
                }
                val isTap = activePointerId != MotionEvent.INVALID_POINTER_ID &&
                    abs(event.rawX - downRawX) <= touchSlop &&
                    abs(event.rawY - downRawY) <= touchSlop
                if (isTap) {
                    if (doubleTapTracker.onTap(event.eventTime, event.rawX, event.rawY)) {
                        callbacks.onRequestClose()
                    }
                } else {
                    doubleTapTracker.reset()
                }
                resetGesture()
                return true
            }
            MotionEvent.ACTION_CANCEL -> {
                if (dragging) callbacks.onDragEnd()
                doubleTapTracker.reset()
                resetGesture()
                return true
            }
        }
        return super.onTouchEvent(event)
    }

    private fun resetGesture() {
        activePointerId = MotionEvent.INVALID_POINTER_ID
        dragging = false
    }

    companion object {
        /** 与 macOS KeyFacePalette.maximumHighlightFillOpacity 一致。 */
        const val MAX_HIGHLIGHT_FILL_OPACITY = 0.15f
    }
}
