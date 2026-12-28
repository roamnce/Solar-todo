package com.finchforge.pomodoist

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PixelFormat
import android.graphics.Point
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Typeface
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import android.view.WindowInsets
import android.view.WindowManager
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import java.util.Locale

/** A compact, independently ticking Android Focus overlay. */
internal class FocusOverlay(
    context: Context,
    private val onAction: (String) -> Unit,
) {
    private val appContext = context.applicationContext
    private val handler = Handler(Looper.getMainLooper())
    private val windowManager =
        appContext.getSystemService(Context.WINDOW_SERVICE) as WindowManager
    private val tick = Runnable {
        content?.invalidate()
        if (attached) scheduleTick()
    }

    private var content: FocusOverlayView? = null
    private var params: WindowManager.LayoutParams? = null
    private var state: State? = null
    private var attached = false
    private var positioned = false
    private var mode = Mode.FLOATING
    private var dockSide = DockSide.RIGHT
    private var safeBounds = Rect()
    private var downX = 0f
    private var downY = 0f
    private var startX = 0
    private var startY = 0
    private var dragging = false

    fun show(next: State) {
        if (!Settings.canDrawOverlays(appContext)) {
            hide()
            return
        }
        if (content == null || content?.style != next.style) {
            detach()
            content = FocusOverlayView(appContext, next.style)
            installTouchHandler(content!!)
        }
        state = next
        content?.setState(next)
        updateWindow()
        if (!attached) {
            try {
                windowManager.addView(content!!, params!!)
                attached = true
            } catch (_: RuntimeException) {
                detach()
                return
            }
        } else {
            runCatching { windowManager.updateViewLayout(content!!, params!!) }
                .onFailure { detach() }
        }
        scheduleTick()
    }

    fun hide() {
        handler.removeCallbacks(tick)
        detach()
    }

    fun dispose() {
        hide()
        content = null
        params = null
        state = null
    }

    private fun detach() {
        if (attached && content != null) {
            runCatching { windowManager.removeViewImmediate(content!!) }
        }
        attached = false
    }

    private fun scheduleTick() {
        handler.removeCallbacks(tick)
        if (state?.paused == false && state?.targetEndAt != null) {
            handler.postDelayed(tick, 1000L)
        }
    }

    private fun updateWindow() {
        val view = content ?: return
        safeBounds = bounds()
        val width = view.widthFor(mode)
        val height = view.heightFor(mode)
        val window = params ?: WindowManager.LayoutParams(
            width,
            height,
            windowType(),
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN,
            PixelFormat.TRANSLUCENT,
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            if (Build.VERSION.SDK_INT >= 30) setFitInsetsTypes(0)
        }.also { params = it }
        window.width = width
        window.height = height

        val xMax = max(safeBounds.left, safeBounds.right - width)
        val yMax = max(safeBounds.top, safeBounds.bottom - height)
        if (mode == Mode.EDGE) {
            window.x = if (dockSide == DockSide.LEFT) safeBounds.left else xMax
            positioned = true
        } else if (!positioned) {
            window.x = max(safeBounds.left + dp(12), xMax - dp(12))
            window.y = safeBounds.top + ((safeBounds.height() - height) * 0.44f).toInt()
            positioned = true
        }
        window.x = window.x.coerceIn(safeBounds.left, xMax)
        window.y = window.y.coerceIn(safeBounds.top, yMax)
    }

    private fun installTouchHandler(view: FocusOverlayView) {
        val slop = ViewConfiguration.get(appContext).scaledTouchSlop
        view.setOnTouchListener { _, event ->
            val window = params ?: return@setOnTouchListener false
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    downX = event.rawX
                    downY = event.rawY
                    startX = window.x
                    startY = window.y
                    dragging = false
                    view.isPressed = true
                    true
                }
                MotionEvent.ACTION_MOVE -> {
                    val dx = event.rawX - downX
                    val dy = event.rawY - downY
                    if (!dragging && dx * dx + dy * dy <= slop * slop) return@setOnTouchListener true
                    dragging = true
                    view.isPressed = false
                    val width = view.widthFor(mode)
                    val height = view.heightFor(mode)
                    val xMax = max(safeBounds.left, safeBounds.right - width)
                    val yMax = max(safeBounds.top, safeBounds.bottom - height)
                    window.y = (startY + dy.toInt()).coerceIn(safeBounds.top, yMax)
                    if (mode == Mode.FLOATING) {
                        window.x = (startX + dx.toInt()).coerceIn(safeBounds.left, xMax)
                    } else {
                        window.x = if (dockSide == DockSide.LEFT) safeBounds.left else xMax
                    }
                    runCatching { windowManager.updateViewLayout(view, window) }
                    true
                }
                MotionEvent.ACTION_UP -> {
                    view.isPressed = false
                    if (!dragging) {
                        view.performClick()
                        if (mode == Mode.EDGE) {
                            expand()
                        } else {
                            view.actionAt(event.x, event.y)?.let(onAction)
                        }
                    } else if (mode == Mode.FLOATING) {
                        val width = view.widthFor(mode)
                        val leftDistance = window.x - safeBounds.left
                        val rightDistance = safeBounds.right - (window.x + width)
                        if (min(leftDistance, rightDistance) <= dp(24)) {
                            dockSide = if (leftDistance <= rightDistance) DockSide.LEFT else DockSide.RIGHT
                            mode = Mode.EDGE
                            updateWindow()
                            runCatching { windowManager.updateViewLayout(view, window) }
                        }
                    }
                    true
                }
                MotionEvent.ACTION_CANCEL -> {
                    view.isPressed = false
                    true
                }
                else -> true
            }
        }
    }

    private fun expand() {
        val view = content ?: return
        val window = params ?: return
        mode = Mode.FLOATING
        val width = view.widthFor(mode)
        val x = if (dockSide == DockSide.LEFT) {
            safeBounds.left + dp(12)
        } else {
            safeBounds.right - width - dp(12)
        }
        window.x = x.coerceIn(safeBounds.left, max(safeBounds.left, safeBounds.right - width))
        updateWindow()
        runCatching { windowManager.updateViewLayout(view, window) }
    }

    @Suppress("DEPRECATION")
    private fun bounds(): Rect {
        val result = if (Build.VERSION.SDK_INT >= 30) {
            val metrics = windowManager.currentWindowMetrics
            val display = metrics.bounds
            val insets = metrics.windowInsets.getInsetsIgnoringVisibility(
                WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout(),
            )
            Rect(insets.left, insets.top, display.width() - insets.right, display.height() - insets.bottom)
        } else {
            val display = windowManager.defaultDisplay
            val full = Point()
            val available = Point()
            display.getRealSize(full)
            display.getSize(available)
            val lateral = max(0, full.x - available.x)
            val bottom = max(0, full.y - available.y)
            val statusId = appContext.resources.getIdentifier("status_bar_height", "dimen", "android")
            val top = if (statusId == 0) dp(24) else appContext.resources.getDimensionPixelSize(statusId)
            Rect(lateral, top, full.x - lateral, full.y - bottom)
        }
        if (result.width() > dp(16) && result.height() > dp(16)) result.inset(dp(8), dp(8))
        return result
    }

    private fun windowType() = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
        WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
    } else {
        WindowManager.LayoutParams.TYPE_PHONE
    }

    private fun dp(value: Int): Int =
        (value * appContext.resources.displayMetrics.density).toInt()

    private enum class Mode { FLOATING, EDGE }

    private enum class DockSide { LEFT, RIGHT }

    private class FocusOverlayView(
        context: Context,
        val style: String,
    ) : View(context) {
        private val surface = Color.rgb(24, 27, 34)
        private val ink = Color.rgb(244, 246, 250)
        private val border = Color.argb(38, 255, 255, 255)
        private val track = Color.argb(38, 255, 255, 255)
        private val accent = Color.rgb(255, 107, 94)
        private val breakAccent = Color.rgb(166, 222, 205)
        private val pausedAccent = Color.rgb(148, 163, 184)
        private val danger = Color.rgb(255, 122, 112)
        private val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG)
        private val strokePaint = Paint(Paint.ANTI_ALIAS_FLAG)
        private val textPaint = Paint(Paint.ANTI_ALIAS_FLAG)
        private val path = Path()
        private val rect = RectF()
        private var state: State? = null

        init {
            elevation = dp(8).toFloat()
            isClickable = true
            importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_YES
        }

        fun setState(next: State) {
            state = next
            contentDescription = description(next)
            invalidate()
        }

        fun widthFor(mode: Mode): Int = when (mode) {
            Mode.EDGE -> dp(34)
            Mode.FLOATING -> if (style == "capsule") dp(168) else dp(96)
        }

        fun heightFor(mode: Mode): Int = when (mode) {
            Mode.EDGE -> dp(82)
            Mode.FLOATING -> if (style == "capsule") dp(44) else dp(96)
        }

        fun actionAt(x: Float, y: Float): String? {
            val next = state ?: return null
            if (style == "capsule") {
                val stop = width.toFloat() - dp(21f)
                val pause = width.toFloat() - dp(52f)
                if (distance(x, y, pause, height / 2f) <= dp(15f)) {
                    return if (next.paused) "resume" else "pause"
                }
                if (distance(x, y, stop, height / 2f) <= dp(15f)) return "stop"
                return null
            }
            val controlY = height.toFloat() - dp(19f)
            if (distance(x, y, width / 2f - dp(12f), controlY) <= dp(14f)) {
                return if (next.paused) "resume" else "pause"
            }
            if (distance(x, y, width / 2f + dp(12f), controlY) <= dp(14f)) return "stop"
            return null
        }

        override fun onDraw(canvas: Canvas) {
            super.onDraw(canvas)
            val next = state ?: return
            if (width == dp(34) && height == dp(82)) {
                drawEdge(canvas, next)
            } else if (style == "capsule") {
                drawCapsule(canvas, next)
            } else {
                drawRadial(canvas, next)
            }
        }

        private fun drawCapsule(canvas: Canvas, next: State) {
            drawSurface(canvas, dp(22).toFloat())
            val color = stateColor(next)
            val centerX = dp(22).toFloat()
            val centerY = height / 2f
            drawRing(canvas, centerX, centerY, dp(10).toFloat(), dp(2.7f), color, progress(next))
            drawText(canvas, timeText(next), dp(65).toFloat(), centerY + dp(6f), sp(16f), ink, true)
            strokePaint.color = border
            strokePaint.strokeWidth = dp(1).toFloat()
            canvas.drawLine(dp(98).toFloat(), dp(13).toFloat(), dp(98).toFloat(), dp(31).toFloat(), strokePaint)
            drawButton(canvas, width - dp(52).toFloat(), centerY, next.paused, color, false)
            drawButton(canvas, width - dp(21).toFloat(), centerY, false, danger, true)
        }

        private fun drawRadial(canvas: Canvas, next: State) {
            val center = width / 2f
            drawSurface(canvas, center)
            val color = stateColor(next)
            drawRadialTicks(canvas, center)
            drawRing(canvas, center, center, dp(41.5f), dp(3.2f), color, progress(next))
            drawText(canvas, timeText(next), center, dp(45f), sp(20f), ink, true)
            val buttonY = height - dp(19).toFloat()
            drawButton(canvas, center - dp(12).toFloat(), buttonY, next.paused, color, false)
            drawButton(canvas, center + dp(12).toFloat(), buttonY, false, danger, true)
        }

        private fun drawEdge(canvas: Canvas, next: State) {
            drawSurface(canvas, dp(14).toFloat())
            val trackX = width / 2f
            val top = dp(12).toFloat()
            val bottom = dp(44).toFloat()
            strokePaint.color = track
            strokePaint.strokeWidth = dp(3.5f)
            strokePaint.strokeCap = Paint.Cap.ROUND
            canvas.drawLine(trackX, top, trackX, bottom, strokePaint)
            strokePaint.color = stateColor(next)
            val fillTop = bottom - (bottom - top) * progress(next)
            canvas.drawLine(trackX, fillTop, trackX, bottom, strokePaint)
            strokePaint.strokeCap = Paint.Cap.BUTT
            val minutes = max(1, ceil(remaining(next) / 60f).toInt())
            drawText(canvas, "${minutes}m", trackX, dp(65f), sp(10.5f), ink, true)
        }

        private fun drawSurface(canvas: Canvas, radius: Float) {
            fillPaint.color = surface
            rect.set(0f, 0f, width.toFloat(), height.toFloat())
            canvas.drawRoundRect(rect, radius, radius, fillPaint)
            strokePaint.color = border
            strokePaint.style = Paint.Style.STROKE
            strokePaint.strokeWidth = dp(1).toFloat()
            canvas.drawRoundRect(rect.left + dp(0.5f), rect.top + dp(0.5f), rect.right - dp(0.5f), rect.bottom - dp(0.5f), radius, radius, strokePaint)
            strokePaint.style = Paint.Style.FILL
        }

        private fun drawRing(
            canvas: Canvas,
            centerX: Float,
            centerY: Float,
            radius: Float,
            stroke: Float,
            color: Int,
            value: Float,
        ) {
            strokePaint.style = Paint.Style.STROKE
            strokePaint.strokeWidth = stroke
            strokePaint.strokeCap = Paint.Cap.ROUND
            strokePaint.color = track
            canvas.drawCircle(centerX, centerY, radius, strokePaint)
            strokePaint.color = color
            rect.set(centerX - radius, centerY - radius, centerX + radius, centerY + radius)
            canvas.drawArc(rect, -90f, 360f * value, false, strokePaint)
            strokePaint.strokeCap = Paint.Cap.BUTT
            strokePaint.style = Paint.Style.FILL
        }

        private fun drawRadialTicks(canvas: Canvas, center: Float) {
            strokePaint.color = Color.argb(42, 255, 255, 255)
            strokePaint.strokeWidth = dp(1.3f)
            strokePaint.strokeCap = Paint.Cap.ROUND
            for (index in 0 until 12) {
                if (index in 5..7) continue
                val angle = Math.toRadians((index * 30 - 90).toDouble())
                val inner = dp(35.4f)
                val outer = dp(37.8f)
                canvas.drawLine(
                    center + cos(angle).toFloat() * inner,
                    center + sin(angle).toFloat() * inner,
                    center + cos(angle).toFloat() * outer,
                    center + sin(angle).toFloat() * outer,
                    strokePaint,
                )
            }
            strokePaint.strokeCap = Paint.Cap.BUTT
        }

        private fun drawButton(
            canvas: Canvas,
            centerX: Float,
            centerY: Float,
            paused: Boolean,
            color: Int,
            stop: Boolean,
        ) {
            fillPaint.color = if (stop) Color.argb(30, 255, 255, 255) else if (paused) color else Color.argb(34, Color.red(color), Color.green(color), Color.blue(color))
            canvas.drawCircle(centerX, centerY, dp(13).toFloat(), fillPaint)
            fillPaint.color = if (paused && !stop) surface else if (stop) danger else color
            if (stop) {
                canvas.drawRoundRect(
                    centerX - dp(4).toFloat(), centerY - dp(4).toFloat(),
                    centerX + dp(4).toFloat(), centerY + dp(4).toFloat(), dp(1.5f), dp(1.5f), fillPaint,
                )
            } else if (paused) {
                path.reset()
                path.moveTo(centerX - dp(3).toFloat(), centerY - dp(5).toFloat())
                path.lineTo(centerX + dp(5).toFloat(), centerY)
                path.lineTo(centerX - dp(3).toFloat(), centerY + dp(5).toFloat())
                path.close()
                canvas.drawPath(path, fillPaint)
            } else {
                canvas.drawRect(centerX - dp(4).toFloat(), centerY - dp(5).toFloat(), centerX - dp(1).toFloat(), centerY + dp(5).toFloat(), fillPaint)
                canvas.drawRect(centerX + dp(1).toFloat(), centerY - dp(5).toFloat(), centerX + dp(4).toFloat(), centerY + dp(5).toFloat(), fillPaint)
            }
        }

        private fun stateColor(next: State): Int = when {
            next.paused -> pausedAccent
            next.phase == "shortBreak" || next.phase == "longBreak" -> breakAccent
            remaining(next) <= 0 -> danger
            else -> accent
        }

        private fun progress(next: State): Float {
            if (next.plannedSeconds <= 0) return if (remaining(next) <= 0) 1f else 0f
            return ((next.plannedSeconds - remaining(next)).toFloat() / next.plannedSeconds)
                .coerceIn(0f, 1f)
        }

        private fun remaining(next: State): Int {
            if (next.paused || next.targetEndAt == null) return next.remainingSeconds.coerceAtLeast(0)
            return ceil((next.targetEndAt - System.currentTimeMillis()).coerceAtLeast(0) / 1000.0)
                .toInt()
        }

        private fun timeText(next: State): String {
            val seconds = remaining(next)
            return "%02d:%02d".format(Locale.US, seconds / 60, seconds % 60)
        }

        private fun drawText(canvas: Canvas, text: String, centerX: Float, baseline: Float, size: Float, color: Int, bold: Boolean) {
            textPaint.color = color
            textPaint.textSize = size
            textPaint.typeface = Typeface.create(Typeface.MONOSPACE, if (bold) Typeface.BOLD else Typeface.NORMAL)
            textPaint.textAlign = Paint.Align.CENTER
            textPaint.isSubpixelText = true
            canvas.drawText(text, centerX, baseline, textPaint)
        }

        private fun description(next: State): String {
            val action = if (next.paused) "继续专注" else "暂停专注"
            return "专注计时，${timeText(next)}，$action，结束专注"
        }

        private fun distance(x: Float, y: Float, otherX: Float, otherY: Float): Float {
            val dx = x - otherX
            val dy = y - otherY
            return kotlin.math.sqrt(dx * dx + dy * dy)
        }

        private fun dp(value: Float): Float = value * resources.displayMetrics.density
        private fun dp(value: Int): Int = (value * resources.displayMetrics.density).toInt()
        private fun sp(value: Float): Float = value * resources.displayMetrics.scaledDensity
    }

    data class State(
        val taskTitle: String?,
        val phase: String,
        val targetEndAt: Long?,
        val paused: Boolean,
        val remainingSeconds: Int,
        val plannedSeconds: Int,
        val style: String,
    )
}
