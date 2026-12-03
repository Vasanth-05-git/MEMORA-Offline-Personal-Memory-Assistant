package com.memora.memora

import android.app.KeyguardManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import android.view.WindowManager
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val CHANNEL = "com.memora.memora/hands_free"

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        configureScreenFlags()
    }

    override fun onResume() {
        super.onResume()
        configureScreenFlags()
    }

    private fun configureScreenFlags() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(
                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON or
                WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON or
                WindowManager.LayoutParams.FLAG_DISMISS_KEYGUARD
            )
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "startHandsFreeService" -> {
                    try {
                        val intent = Intent(this, HandsFreeService::class.java)
                        ContextCompat.startForegroundService(this, intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("SERVICE_START_FAILED", e.message, null)
                    }
                }
                "stopHandsFreeService" -> {
                    try {
                        val intent = Intent(this, HandsFreeService::class.java)
                        stopService(intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("SERVICE_STOP_FAILED", e.message, null)
                    }
                }
                                "scheduleReminder" -> {
                    try {
                        val id = call.argument<String>("id") ?: System.currentTimeMillis().toString()
                        val title = call.argument<String>("title") ?: "MEMORA Reminder"
                        val summary = call.argument<String>("summary") ?: ""
                        val triggerAtMillis = call.argument<Long>("triggerAtMillis") ?: (System.currentTimeMillis() + 60000L)
                        val notifyMode = call.argument<String>("notifyMode") ?: "alarm"
                        val recurrenceRule = call.argument<String>("recurrenceRule") ?: ""
                        
                        ReminderReceiver.scheduleReminder(this, id, title, summary, triggerAtMillis, notifyMode, recurrenceRule)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("REMINDER_SCHEDULE_ERROR", e.message, null)
                    }
                }
                "cancelReminder" -> {
                    try {
                        val id = call.argument<String>("id") ?: ""
                        ReminderReceiver.cancelReminder(this, id)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("REMINDER_CANCEL_ERROR", e.message, null)
                    }
                }
                "wakeUpScreen" -> {
                    wakeUpScreen()
                    result.success(true)
                }
                "requestIgnoreBatteryOptimizations" -> {
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                            val powerManager = getSystemService(Context.POWER_SERVICE) as PowerManager
                            if (!powerManager.isIgnoringBatteryOptimizations(packageName)) {
                                val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                                    data = Uri.parse("package:$packageName")
                                }
                                startActivity(intent)
                            }
                        }
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("BATTERY_OPT_ERROR", e.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun wakeUpScreen() {
        runOnUiThread {
            try {
                configureScreenFlags()

                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
                    val keyguardManager = getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
                    keyguardManager?.requestDismissKeyguard(this, null)
                }

                // Call service trigger to perform FullScreenIntent and WakeLock
                HandsFreeService.instance?.triggerWakeup() ?: run {
                    val powerManager = getSystemService(Context.POWER_SERVICE) as PowerManager
                    @Suppress("DEPRECATION")
                    val screenLock = powerManager.newWakeLock(
                        PowerManager.SCREEN_BRIGHT_WAKE_LOCK or
                        PowerManager.ACQUIRE_CAUSES_WAKEUP or
                        PowerManager.ON_AFTER_RELEASE,
                        "memora:screen_wakeup_fallback"
                    )
                    screenLock.acquire(10000L)

                    val bringToFrontIntent = Intent(this, MainActivity::class.java).apply {
                        addFlags(
                            Intent.FLAG_ACTIVITY_NEW_TASK or
                            Intent.FLAG_ACTIVITY_REORDER_TO_FRONT or
                            Intent.FLAG_ACTIVITY_SINGLE_TOP
                        )
                    }
                    startActivity(bringToFrontIntent)
                }
            } catch (e: Exception) {
                e.printStackTrace()
            }
        }
    }
}

