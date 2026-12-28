package com.finchforge.pomodoist

import android.content.ActivityNotFoundException
import android.content.ComponentName
import android.content.pm.PackageManager
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var androidSpeech: AndroidSpeechChannel? = null
    private var focusChannel: MethodChannel? = null

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        androidSpeech?.dispose()
        androidSpeech = null
        focusChannel?.setMethodCallHandler(null)
        focusChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        androidSpeech = AndroidSpeechChannel(this, flutterEngine.dartExecutor.binaryMessenger)
        focusChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "pomodoist/android_focus")
        focusChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "sync" -> {
                    val values = (call.arguments as? Map<*, *>)?.entries
                        ?.associate { it.key.toString() to it.value }
                    if (values == null) {
                        result.error("invalid_snapshot", "Missing Focus snapshot.", null)
                    } else {
                        FocusTimerService.sync(this, values)
                        result.success(null)
                    }
                }
                "clear" -> {
                    FocusTimerService.clear(this)
                    result.success(null)
                }
                "consumePendingAction" -> result.success(
                    FocusTimerService.consumePendingAction(this),
                )
                "ackPendingAction" -> {
                    val action = call.arguments as? String
                    if (action == null) {
                        result.error("invalid_action", "Missing Focus action.", null)
                    } else {
                        FocusTimerService.acknowledgePendingAction(this, action)
                        result.success(null)
                    }
                }
                "canDrawOverlays" -> result.success(Settings.canDrawOverlays(this))
                "openOverlaySettings" -> {
                    try {
                        startActivity(
                            Intent(
                                Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                                Uri.parse("package:$packageName"),
                            ),
                        )
                        result.success(null)
                    } catch (_: ActivityNotFoundException) {
                        result.error(
                            "overlay_settings_unavailable",
                            "Unable to open overlay settings.",
                            null,
                        )
                    }
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "pomodoist/app_icon")
            .setMethodCallHandler { call, result ->
                val pomo = ComponentName(packageName, "com.finchforge.pomodoist.PomoLauncher")
                val classic = ComponentName(packageName, "com.finchforge.pomodoist.ClassicLauncher")
                if (call.method == "getIcon") {
                    result.success(if (packageManager.getComponentEnabledSetting(classic) == PackageManager.COMPONENT_ENABLED_STATE_ENABLED) "classic" else "icon-light-pomo")
                } else if (call.method == "setIcon") {
                    val icon = (call.arguments as? Map<*, *>)?.get("icon") as? String
                    if (icon != "icon-light-pomo" && icon != "classic") {
                        result.error("invalid_icon", "Unsupported app icon.", null)
                    } else {
                        val selected = if (icon == "classic") classic else pomo
                        val other = if (icon == "classic") pomo else classic
                        val previousSelected = packageManager.getComponentEnabledSetting(selected)
                        val previousOther = packageManager.getComponentEnabledSetting(other)
                        try {
                            packageManager.setComponentEnabledSetting(selected, PackageManager.COMPONENT_ENABLED_STATE_ENABLED, PackageManager.DONT_KILL_APP)
                            packageManager.setComponentEnabledSetting(other, PackageManager.COMPONENT_ENABLED_STATE_DISABLED, PackageManager.DONT_KILL_APP)
                            result.success(null)
                        } catch (error: Exception) {
                            try {
                                packageManager.setComponentEnabledSetting(other, previousOther, PackageManager.DONT_KILL_APP)
                                packageManager.setComponentEnabledSetting(selected, previousSelected, PackageManager.DONT_KILL_APP)
                            } catch (_: Exception) { /* Keep at least the selected launcher enabled. */ }
                            result.error("icon_failed", error.message, null)
                        }
                    }
                } else { result.notImplemented() }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "pomodoist/voice_settings")
            .setMethodCallHandler { call, result ->
                if (call.method != "openMicrophoneSettings") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                try {
                    startActivity(Intent(
                        Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        Uri.parse("package:$packageName"),
                    ))
                    result.success(true)
                } catch (_: ActivityNotFoundException) {
                    result.success(false)
                } catch (_: SecurityException) {
                    result.success(false)
                }
            }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val action = intent.getStringExtra(FocusTimerService.EXTRA_NOTIFICATION_ACTION)
            ?: return
        Handler(Looper.getMainLooper()).post {
            focusChannel?.invokeMethod("focusAction", action)
        }
    }
}
