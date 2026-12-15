package com.honlnk.heying

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import android.view.ViewGroup
import kotlin.math.abs

/** 触摸结果：主界面据此触发关闭或拖动窗口。 */
interface KeymapPanelCallbacks {
    fun onRequestClose()
    fun onDrag(dx: Float, dy: Float)
    fun onDragEnd()
}

/**
 * 悬浮键位面板本体：背景、键盘底板、26 个键面和右上角关闭按钮全部在此自绘。
 * 只读展示，不接收任何输入内容；点击键位不产生动作。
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

    private val closeTint = palette.textSecondary.argb()
    private val closePressedFill = palette.accent.argb(0.14f)
    private val panelFill = palette.background.argb()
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
    private val closePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = closeTint
        strokeWidth = 1.8f * density
        strokeCap = Paint.Cap.ROUND
        style = Paint.Style.STROKE
    }

    private val touchSlop = ViewConfiguration.get(context).scaledTouchSlop
    private var downX = 0f
    private var downY = 0f
    private var lastX = 0f
    private var lastY = 0f
    private var dragging = false
    private var downInClose = false
    private var closePressed = false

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
        drawPanelBackground(canvas)
        drawKeyboard(canvas)
        drawCloseButton(canvas)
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

    private fun drawKeyboard(canvas: Canvas) {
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
                drawKey(canvas, key, layout.keyRect(row, column))
            }
        }
    }

    private fun drawKey(canvas: Canvas, key: FlypyKey, keyRect: KeyRect) {
        roundRect(keyRect.left, keyRect.top, keyRect.right, keyRect.bottom, layout.keyCornerRadius)
        fillPaint.color = keyFill
        canvas.drawRoundRect(rect, layout.keyCornerRadius, layout.keyCornerRadius, fillPaint)
        strokePaint.color = keyBorder
        strokePaint.strokeWidth = 0.6f * density
        canvas.drawRoundRect(rect, layout.keyCornerRadius, layout.keyCornerRadius, strokePaint)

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

    private fun drawCloseButton(canvas: Canvas) {
        val close = layout.closeRect()
        val centerX = (close.left + close.right) / 2f
        val centerY = (close.top + close.bottom) / 2f

        if (closePressed) {
            val radius = layout.closeButtonSize * 0.38f
            fillPaint.color = closePressedFill
            canvas.drawCircle(centerX, centerY, radius, fillPaint)
        }

        val half = layout.closeIconSize / 2f
        canvas.drawLine(centerX - half, centerY - half, centerX + half, centerY + half, closePaint)
        canvas.drawLine(centerX + half, centerY - half, centerX - half, centerY + half, closePaint)
    }

    private fun roundRect(left: Float, top: Float, right: Float, bottom: Float, radius: Float) {
        rect.set(left, top, right, bottom)
    }

    @SuppressLint("ClickableViewAccessibility")
    override fun onTouchEvent(event: MotionEvent): Boolean {
        val x = event.x
        val y = event.y
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                downX = x
                downY = y
                lastX = x
                lastY = y
                dragging = false
                downInClose = layout.closeRect().contains(x, y)
                closePressed = downInClose
                invalidate()
                return true
            }
            MotionEvent.ACTION_MOVE -> {
                val totalDx = x - downX
                val totalDy = y - downY
                if (!dragging && !downInClose && (abs(totalDx) > touchSlop || abs(totalDy) > touchSlop)) {
                    dragging = true
                    lastX = x
                    lastY = y
                    closePressed = false
                    invalidate()
                    callbacks.onDrag(0f, 0f) // 确保位置初始化一致
                    return true
                }
                if (dragging) {
                    callbacks.onDrag(x - lastX, y - lastY)
                    lastX = x
                    lastY = y
                }
                return true
            }
            MotionEvent.ACTION_UP -> {
                val wasClose = downInClose && !dragging && layout.closeRect().contains(x, y)
                if (dragging) callbacks.onDragEnd()
                dragging = false
                downInClose = false
                if (closePressed) {
                    closePressed = false
                    invalidate()
                }
                if (wasClose) callbacks.onRequestClose()
                return true
            }
            MotionEvent.ACTION_CANCEL -> {
                if (dragging) callbacks.onDragEnd()
                dragging = false
                downInClose = false
                if (closePressed) {
                    closePressed = false
                    invalidate()
                }
                return true
            }
        }
        return super.onTouchEvent(event)
    }
}
