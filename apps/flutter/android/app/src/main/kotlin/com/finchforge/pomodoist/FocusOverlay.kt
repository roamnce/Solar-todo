package com.finchforge.pomodoist

import android.content.Context
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.SystemClock
import android.provider.Settings
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.widget.Button
import android.widget.Chronometer
import android.widget.LinearLayout
import android.widget.TextView

internal class FocusOverlay(
    context: Context,
    private val onAction: (String) -> Unit,
) {
    private val appContext = context.applicationContext
    private val windowManager =
        appContext.getSystemService(Context.WINDOW_SERVICE) as WindowManager
    private var root: LinearLayout? = null
    private var title: TextView? = null
    private var clock: Chronometer? = null
    private var toggle: Button? = null
    private var params: WindowManager.LayoutParams? = null
    private var attached = false

    fun show(state: State) {
        if (!Settings.canDrawOverlays(appContext)) {
            hide()
            return
        }
        ensureView()
        render(state)
        if (!attached) {
            windowManager.addView(root, params)
            attached = true
        }
    }

    fun hide() {
        if (!attached) return
        runCatching { windowManager.removeView(root) }
        attached = false
    }

    fun dispose() {
        hide()
        root = null
        title = null
        clock = null
        toggle = null
    }

    private fun ensureView() {
        if (root != null) return
        val container = LinearLayout(appContext).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(12), dp(8), dp(8), dp(8))
            background = GradientDrawable().apply {
                setColor(Color.rgb(32, 32, 36))
                cornerRadius = dp(18).toFloat()
                setStroke(dp(1), Color.rgb(86, 86, 94))
            }
            elevation = dp(8).toFloat()
        }
        val textColumn = LinearLayout(appContext).apply {
            orientation = LinearLayout.VERTICAL
            layoutParams = LinearLayout.LayoutParams(0, -2, 1f)
        }
        title = TextView(appContext).apply {
            setTextColor(Color.LTGRAY)
            textSize = 11f
        }
        clock = Chronometer(appContext).apply {
            setTextColor(Color.WHITE)
            textSize = 22f
            typeface = android.graphics.Typeface.MONOSPACE
            setSingleLine(true)
        }
        textColumn.addView(title)
        textColumn.addView(clock)
        container.addView(textColumn)

        val controls = LinearLayout(appContext).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
        }
        toggle = button("Pause")
        val stop = button("Stop")
        controls.addView(toggle)
        controls.addView(stop)
        toggle?.setOnClickListener {
            onAction(if (toggle?.text == "Resume") "resume" else "pause")
        }
        stop.setOnClickListener { onAction("stop") }
        container.addView(controls)

        val windowType = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        } else {
            WindowManager.LayoutParams.TYPE_PHONE
        }
        params = WindowManager.LayoutParams(
            dp(280),
            WindowManager.LayoutParams.WRAP_CONTENT,
            windowType,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
            PixelFormat.TRANSLUCENT,
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            x = dp(16)
            y = dp(96)
        }
        installDragHandler(container)
        root = container
    }

    private fun render(state: State) {
        title?.text = listOfNotNull(phaseLabel(state.phase), state.taskTitle)
            .joinToString(" · ")
        toggle?.text = if (state.paused) "Resume" else "Pause"
        val targetEndAt = state.targetEndAt
        val currentClock = clock ?: return
        if (!state.paused && targetEndAt != null) {
            currentClock.base = SystemClock.elapsedRealtime() +
                (targetEndAt - System.currentTimeMillis()).coerceAtLeast(0L)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                currentClock.isCountDown = true
            }
            currentClock.start()
        } else {
            currentClock.stop()
            currentClock.text = formatSeconds(state.remainingSeconds)
        }
    }

    private fun installDragHandler(container: View) {
        container.setOnTouchListener(object : View.OnTouchListener {
            private var downX = 0f
            private var downY = 0f
            private var startX = 0
            private var startY = 0

            override fun onTouch(view: View, event: MotionEvent): Boolean {
                val current = params ?: return false
                when (event.actionMasked) {
                    MotionEvent.ACTION_DOWN -> {
                        downX = event.rawX
                        downY = event.rawY
                        startX = current.x
                        startY = current.y
                        return true
                    }
                    MotionEvent.ACTION_MOVE -> {
                        current.x = startX + (event.rawX - downX).toInt()
                        current.y = startY + (event.rawY - downY).toInt()
                        if (attached) windowManager.updateViewLayout(container, current)
                        return true
                    }
                    MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> return true
                }
                return false
            }
        })
    }

    private fun button(label: String) = Button(appContext).apply {
        text = label
        textSize = 10f
        minHeight = 0
        minimumHeight = 0
        setPadding(dp(6), 0, dp(6), 0)
        layoutParams = LinearLayout.LayoutParams(dp(64), dp(30))
    }

    private fun phaseLabel(phase: String) = when (phase) {
        "shortBreak" -> "Short break"
        "longBreak" -> "Long break"
        else -> "Focus"
    }

    private fun formatSeconds(seconds: Int): String {
        val safe = seconds.coerceAtLeast(0)
        return "%02d:%02d".format(safe / 60, safe % 60)
    }

    private fun dp(value: Int): Int =
        (value * appContext.resources.displayMetrics.density).toInt()

    data class State(
        val taskTitle: String?,
        val phase: String,
        val targetEndAt: Long?,
        val paused: Boolean,
        val remainingSeconds: Int,
    )
}
