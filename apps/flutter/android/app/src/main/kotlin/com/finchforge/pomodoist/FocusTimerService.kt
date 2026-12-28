package com.finchforge.pomodoist

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.os.SystemClock
import android.provider.Settings
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import org.json.JSONObject

class FocusTimerService : Service() {
    private var snapshot: Snapshot? = null
    private lateinit var overlay: FocusOverlay

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
        overlay = FocusOverlay(this) { action ->
            recordPendingAction(action)
            launchApp()
        }
        snapshot = readSnapshot()
        snapshot?.let { renderOverlay(it) }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        var sticky = true
        when (intent?.action) {
            ACTION_SYNC -> {
                snapshot = Snapshot.from(intent)
                saveSnapshot(snapshot!!)
                sticky = startForegroundSafely(snapshot!!)
                renderOverlay(snapshot!!)
            }
            ACTION_PAUSE, ACTION_RESUME, ACTION_STOP, ACTION_OPEN -> {
                recordPendingAction(intent.action!!.removePrefix(ACTION_PREFIX).lowercase())
                snapshot?.let { sticky = startForegroundSafely(it) }
                snapshot?.let { renderOverlay(it) }
                launchApp()
            }
            else -> snapshot?.let {
                sticky = startForegroundSafely(it)
                renderOverlay(it)
            }
        }
        return if (sticky) START_STICKY else START_NOT_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onDestroy() {
        if (::overlay.isInitialized) overlay.dispose()
        super.onDestroy()
    }

    private fun renderOverlay(value: Snapshot) {
        if (!value.overlayEnabled || !Settings.canDrawOverlays(this)) {
            overlay.hide()
            return
        }
        val power = getSystemService(PowerManager::class.java)
        if (power != null && !power.isInteractive) {
            overlay.hide()
            return
        }
        overlay.show(
            FocusOverlay.State(
                taskTitle = value.taskTitle,
                phase = value.phase,
                targetEndAt = value.targetEndAt,
                paused = value.paused,
                remainingSeconds = value.remainingSeconds,
                plannedSeconds = value.plannedSeconds,
                style = value.style,
            ),
        )
    }

    private fun startForegroundSafely(value: Snapshot): Boolean {
        return try {
            startForeground(NOTIFICATION_ID, notification(value))
            true
        } catch (_: SecurityException) {
            stopSelf()
            false
        }
    }

    private fun notification(value: Snapshot): Notification {
        val builder = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle("Pomodoist Focus")
            .setContentText(contentText(value))
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setContentIntent(pendingActivityIntent())
            .addAction(
                0,
                if (value.paused) "Resume" else "Pause",
                pendingServiceIntent(if (value.paused) ACTION_RESUME else ACTION_PAUSE),
            )
            .addAction(0, "Stop", pendingServiceIntent(ACTION_STOP))

        if (!value.paused && value.targetEndAt != null) {
            val remainingMillis =
                (value.targetEndAt!! - System.currentTimeMillis()).coerceAtLeast(0L)
            builder
                .setUsesChronometer(true)
                .setWhen(SystemClock.elapsedRealtime() + remainingMillis)
                .setChronometerCountDown(true)
        }
        return builder.build()
    }

    private fun contentText(value: Snapshot): String {
        val phase = when (value.phase) {
            "shortBreak" -> "Short break"
            "longBreak" -> "Long break"
            else -> "Focus"
        }
        val task = value.taskTitle?.takeIf { it.isNotBlank() }
        if (value.paused) return listOfNotNull(phase, task, "Paused").joinToString(" · ")
        if (value.targetEndAt == null) {
            return listOfNotNull(phase, task, formatSeconds(value.remainingSeconds))
                .joinToString(" · ")
        }
        return listOfNotNull(phase, task).joinToString(" · ")
    }

    private fun pendingActivityIntent(): PendingIntent {
        val intent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_CLEAR_TOP or
                Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        return PendingIntent.getActivity(this, REQUEST_OPEN, intent, pendingFlags())
    }

    private fun pendingServiceIntent(action: String): PendingIntent {
        val intent = Intent(this, FocusTimerService::class.java).setAction(action)
        val request = when (action) {
            ACTION_PAUSE -> REQUEST_PAUSE
            ACTION_RESUME -> REQUEST_RESUME
            else -> REQUEST_STOP
        }
        return PendingIntent.getService(this, request, intent, pendingFlags())
    }

    private fun launchApp() {
        val intent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_CLEAR_TOP or
                Intent.FLAG_ACTIVITY_SINGLE_TOP
            putExtra(EXTRA_NOTIFICATION_ACTION, pendingAction())
        }
        startActivity(intent)
    }

    private fun pendingFlags(): Int =
        PendingIntent.FLAG_UPDATE_CURRENT or
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                PendingIntent.FLAG_IMMUTABLE
            } else {
                0
            }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            "Focus timer",
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            description = "Ongoing Focus timer"
        }
        getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
    }

    private fun readSnapshot(): Snapshot? {
        val encoded = getSharedPreferences(PREFERENCES, MODE_PRIVATE)
            .getString(KEY_SNAPSHOT, null) ?: return null
        return runCatching { Snapshot.from(JSONObject(encoded)) }.getOrNull()
    }

    private fun saveSnapshot(value: Snapshot) {
        getSharedPreferences(PREFERENCES, MODE_PRIVATE).edit()
            .putString(KEY_SNAPSHOT, value.toJson().toString())
            .apply()
    }

    private fun recordPendingAction(action: String) {
        getSharedPreferences(PREFERENCES, MODE_PRIVATE).edit()
            .putString(KEY_PENDING_ACTION, action)
            .apply()
    }

    private fun pendingAction(): String? =
        getSharedPreferences(PREFERENCES, MODE_PRIVATE)
            .getString(KEY_PENDING_ACTION, null)

    companion object {
        private const val ACTION_PREFIX = "com.finchforge.pomodoist.focus."
        const val ACTION_SYNC = "${ACTION_PREFIX}SYNC"
        const val ACTION_PAUSE = "${ACTION_PREFIX}PAUSE"
        const val ACTION_RESUME = "${ACTION_PREFIX}RESUME"
        const val ACTION_STOP = "${ACTION_PREFIX}STOP"
        const val ACTION_OPEN = "${ACTION_PREFIX}OPEN"
        const val EXTRA_NOTIFICATION_ACTION = "com.finchforge.pomodoist.focus.ACTION"
        private const val CHANNEL_ID = "pomodoist_focus_ongoing"
        private const val NOTIFICATION_ID = 4101
        private const val PREFERENCES = "pomodoist_focus_timer"
        private const val KEY_SNAPSHOT = "snapshot"
        private const val KEY_PENDING_ACTION = "pending_action"
        private const val REQUEST_OPEN = 4102
        private const val REQUEST_PAUSE = 4103
        private const val REQUEST_RESUME = 4104
        private const val REQUEST_STOP = 4105

        fun sync(context: Context, values: Map<String, Any?>) {
            val intent = Intent(context, FocusTimerService::class.java)
                .setAction(ACTION_SYNC)
                .putExtra("runId", values["runId"] as? String)
                .putExtra("taskId", values["taskId"] as? String)
                .putExtra("taskTitle", values["taskTitle"] as? String)
                .putExtra("phase", values["phase"] as? String ?: "work")
                .putExtra("targetEndAt", (values["targetEndAt"] as? Number)?.toLong() ?: 0L)
                .putExtra("paused", values["paused"] as? Boolean ?: false)
                .putExtra("remainingSeconds", (values["remainingSeconds"] as? Number)?.toInt() ?: 0)
                .putExtra("plannedSeconds", (values["plannedSeconds"] as? Number)?.toInt() ?: 0)
                .putExtra("cycle", (values["cycle"] as? Number)?.toInt() ?: 0)
                .putExtra("style", values["style"] as? String ?: "radial")
                .putExtra("overlayEnabled", values["overlayEnabled"] as? Boolean ?: false)
            ContextCompat.startForegroundService(context, intent)
        }

        fun clear(context: Context) {
            context.stopService(Intent(context, FocusTimerService::class.java))
            context.getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE).edit()
                .remove(KEY_SNAPSHOT)
                .remove(KEY_PENDING_ACTION)
                .apply()
        }

        fun consumePendingAction(context: Context): String? =
            context.getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE)
                .getString(KEY_PENDING_ACTION, null)

        fun acknowledgePendingAction(context: Context, action: String) {
            val preferences = context.getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE)
            if (preferences.getString(KEY_PENDING_ACTION, null) == action) {
                preferences.edit().remove(KEY_PENDING_ACTION).apply()
            }
        }
    }

    private data class Snapshot(
        val runId: String,
        val taskId: String?,
        val taskTitle: String?,
        val phase: String,
        val targetEndAt: Long?,
        val paused: Boolean,
        val remainingSeconds: Int,
        val plannedSeconds: Int,
        val cycle: Int,
        val style: String,
        val overlayEnabled: Boolean,
    ) {
        fun toJson() = JSONObject().apply {
            put("runId", runId)
            put("taskId", taskId)
            put("taskTitle", taskTitle)
            put("phase", phase)
            put("targetEndAt", targetEndAt ?: JSONObject.NULL)
            put("paused", paused)
            put("remainingSeconds", remainingSeconds)
            put("plannedSeconds", plannedSeconds)
            put("cycle", cycle)
            put("style", style)
            put("overlayEnabled", overlayEnabled)
        }

        companion object {
            fun from(intent: Intent) = Snapshot(
                runId = intent.getStringExtra("runId") ?: error("Missing runId"),
                taskId = intent.getStringExtra("taskId"),
                taskTitle = intent.getStringExtra("taskTitle"),
                phase = intent.getStringExtra("phase") ?: "work",
                targetEndAt = intent.getLongExtra("targetEndAt", 0L).takeIf { it > 0 },
                paused = intent.getBooleanExtra("paused", false),
                remainingSeconds = intent.getIntExtra("remainingSeconds", 0),
                plannedSeconds = intent.getIntExtra("plannedSeconds", 0),
                cycle = intent.getIntExtra("cycle", 0),
                style = intent.getStringExtra("style") ?: "radial",
                overlayEnabled = intent.getBooleanExtra("overlayEnabled", false),
            )

            fun from(json: JSONObject) = Snapshot(
                runId = json.getString("runId"),
                taskId = if (json.isNull("taskId")) null else
                    json.optString("taskId").takeIf { it.isNotEmpty() },
                taskTitle = if (json.isNull("taskTitle")) null else
                    json.optString("taskTitle").takeIf { it.isNotEmpty() },
                phase = json.optString("phase", "work"),
                targetEndAt = if (json.isNull("targetEndAt")) null else json.optLong("targetEndAt"),
                paused = json.optBoolean("paused", false),
                remainingSeconds = json.optInt("remainingSeconds", 0),
                plannedSeconds = json.optInt("plannedSeconds", 0),
                cycle = json.optInt("cycle", 0),
                style = json.optString("style", "radial"),
                overlayEnabled = json.optBoolean("overlayEnabled", false),
            )
        }
    }
}

private fun formatSeconds(seconds: Int): String {
    val safe = seconds.coerceAtLeast(0)
    return "%02d:%02d".format(safe / 60, safe % 60)
}
