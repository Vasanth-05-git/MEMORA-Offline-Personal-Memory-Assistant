package com.memora.memora

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import androidx.core.app.NotificationCompat
import java.util.Locale

class ReminderReceiver : BroadcastReceiver() {

    companion object {
        const val ALARM_CHANNEL_ID = "memora_alarm_reminders_channel_v2"
        const val VOICE_CHANNEL_ID = "memora_voice_reminders_channel_v2"
        const val ACTION_SHOW_REMINDER = "com.memora.memora.SHOW_REMINDER"
        const val EXTRA_ID = "reminder_id"
        const val EXTRA_TITLE = "reminder_title"
        const val EXTRA_SUMMARY = "reminder_summary"
        const val EXTRA_NOTIFY_MODE = "notify_mode"
        const val EXTRA_RECURRENCE_RULE = "recurrence_rule"

        fun scheduleReminder(
            context: Context,
            id: String,
            title: String,
            summary: String,
            triggerAtMillis: Long,
            notifyMode: String = "alarm",
            recurrenceRule: String = ""
        ) {
            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
            val intent = Intent(context, ReminderReceiver::class.java).apply {
                action = ACTION_SHOW_REMINDER
                putExtra(EXTRA_ID, id)
                putExtra(EXTRA_TITLE, title)
                putExtra(EXTRA_SUMMARY, summary)
                putExtra(EXTRA_NOTIFY_MODE, notifyMode)
                putExtra(EXTRA_RECURRENCE_RULE, recurrenceRule)
            }

            val requestCode = id.hashCode()
            val pendingIntent = PendingIntent.getBroadcast(
                context,
                requestCode,
                intent,
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                } else {
                    PendingIntent.FLAG_UPDATE_CURRENT
                }
            )

            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    alarmManager.setExactAndAllowWhileIdle(
                        AlarmManager.RTC_WAKEUP,
                        triggerAtMillis,
                        pendingIntent
                    )
                } else {
                    alarmManager.setExact(
                        AlarmManager.RTC_WAKEUP,
                        triggerAtMillis,
                        pendingIntent
                    )
                }
            } catch (e: Exception) {
                alarmManager.set(AlarmManager.RTC_WAKEUP, triggerAtMillis, pendingIntent)
            }
        }

        fun cancelReminder(context: Context, id: String) {
            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
            val intent = Intent(context, ReminderReceiver::class.java).apply {
                action = ACTION_SHOW_REMINDER
            }
            val requestCode = id.hashCode()
            val pendingIntent = PendingIntent.getBroadcast(
                context,
                requestCode,
                intent,
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                } else {
                    PendingIntent.FLAG_UPDATE_CURRENT
                }
            )
            alarmManager.cancel(pendingIntent)
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        val title = intent.getStringExtra(EXTRA_TITLE) ?: "MEMORA Reminder"
        val summary = intent.getStringExtra(EXTRA_SUMMARY) ?: "Time for your scheduled reminder!"
        val id = intent.getStringExtra(EXTRA_ID) ?: System.currentTimeMillis().toString()
        val notifyMode = intent.getStringExtra(EXTRA_NOTIFY_MODE) ?: "alarm"
        val recurrenceRule = intent.getStringExtra(EXTRA_RECURRENCE_RULE) ?: ""

        // If recurring ("daily", "weekly", "hourly"), schedule the next occurrence automatically (Section III-G)
        if (recurrenceRule.isNotEmpty()) {
            val intervalMs = when (recurrenceRule.lowercase()) {
                "hourly" -> 60L * 60L * 1000L
                "weekly" -> 7L * 24L * 60L * 60L * 1000L
                "daily" -> 24L * 60L * 60L * 1000L
                else -> 0L
            }
            if (intervalMs > 0L) {
                scheduleReminder(
                    context,
                    id,
                    title,
                    summary,
                    System.currentTimeMillis() + intervalMs,
                    notifyMode,
                    recurrenceRule
                )
            }
        }

        // 1. Wake the device screen
        var screenLock: PowerManager.WakeLock? = null
        try {
            val powerManager = context.getSystemService(Context.POWER_SERVICE) as PowerManager
            @Suppress("DEPRECATION")
            screenLock = powerManager.newWakeLock(
                PowerManager.SCREEN_BRIGHT_WAKE_LOCK or
                PowerManager.ACQUIRE_CAUSES_WAKEUP or
                PowerManager.ON_AFTER_RELEASE,
                "memora:reminder_wakeup"
            )
            screenLock.acquire(15000L)
        } catch (_: Exception) {}

        // 2. Open app intent
        val openIntent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        val pendingIntent = PendingIntent.getActivity(
            context,
            id.hashCode(),
            openIntent,
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            } else {
                PendingIntent.FLAG_UPDATE_CURRENT
            }
        )

        val notificationManager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

        if (notifyMode == "voice") {
            // ── VOICE NOTIFICATION MODE ──
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val voiceChannel = NotificationChannel(
                    VOICE_CHANNEL_ID,
                    "MEMORA Voice Reminders",
                    NotificationManager.IMPORTANCE_HIGH
                ).apply {
                    description = "Speaks scheduled reminders aloud without competing alarm tones"
                    enableVibration(true)
                    enableLights(true)
                    setShowBadge(true)
                    lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                    setSound(null, null)
                }
                notificationManager.createNotificationChannel(voiceChannel)
            }

            val voiceNotification = NotificationCompat.Builder(context, VOICE_CHANNEL_ID)
                .setSmallIcon(R.mipmap.ic_launcher)
                .setContentTitle("🔊 $title")
                .setContentText(summary)
                .setStyle(NotificationCompat.BigTextStyle().bigText(summary))
                .setPriority(NotificationCompat.PRIORITY_MAX)
                .setCategory(NotificationCompat.CATEGORY_REMINDER)
                .setVisibility(Notification.VISIBILITY_PUBLIC)
                .setContentIntent(pendingIntent)
                .setAutoCancel(true)
                .setVibrate(longArrayOf(0, 300, 150, 300))
                .setFullScreenIntent(pendingIntent, true)
                .build()

            notificationManager.notify(id.hashCode(), voiceNotification)

            // Speak aloud via native Android TTS using goAsync() so receiver stays alive
            val pendingResult = goAsync()
            val handler = Handler(Looper.getMainLooper())
            var tts: TextToSpeech? = null
            var finished = false

            fun finishVoice() {
                if (finished) return
                finished = true
                try { tts?.stop() } catch (_: Exception) {}
                try { tts?.shutdown() } catch (_: Exception) {}
                try { if (screenLock?.isHeld == true) screenLock.release() } catch (_: Exception) {}
                try { pendingResult.finish() } catch (_: Exception) {}
            }

            handler.postDelayed({ finishVoice() }, 12000L)

            tts = TextToSpeech(context.applicationContext) { status ->
                if (status == TextToSpeech.SUCCESS) {
                    try {
                        tts?.language = Locale.US
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                            tts?.setAudioAttributes(
                                AudioAttributes.Builder()
                                    .setUsage(AudioAttributes.USAGE_ALARM)
                                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                                    .build()
                            )
                        }
                        tts?.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                            override fun onStart(utteranceId: String?) {}
                            override fun onDone(utteranceId: String?) {
                                handler.post { finishVoice() }
                            }
                            @Deprecated("Deprecated in Java")
                            override fun onError(utteranceId: String?) {
                                handler.post { finishVoice() }
                            }
                        })
                        tts?.speak("Reminder: $summary", TextToSpeech.QUEUE_FLUSH, null, "memora_rem_$id")
                    } catch (_: Exception) {
                        handler.post { finishVoice() }
                    }
                } else {
                    handler.post { finishVoice() }
                }
            }
        } else {
            // ── ALARM MODE ──
            val alarmUri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
                ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val audioAttrs = AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ALARM)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()
                val alarmChannel = NotificationChannel(
                    ALARM_CHANNEL_ID,
                    "MEMORA Alarm Reminders",
                    NotificationManager.IMPORTANCE_HIGH
                ).apply {
                    description = "Rings an alarm when scheduled reminders are due"
                    enableVibration(true)
                    enableLights(true)
                    setShowBadge(true)
                    lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                    setSound(alarmUri, audioAttrs)
                }
                notificationManager.createNotificationChannel(alarmChannel)
            }

            val alarmNotification = NotificationCompat.Builder(context, ALARM_CHANNEL_ID)
                .setSmallIcon(R.mipmap.ic_launcher)
                .setContentTitle("⏰ $title")
                .setContentText(summary)
                .setStyle(NotificationCompat.BigTextStyle().bigText(summary))
                .setPriority(NotificationCompat.PRIORITY_MAX)
                .setCategory(NotificationCompat.CATEGORY_ALARM)
                .setVisibility(Notification.VISIBILITY_PUBLIC)
                .setContentIntent(pendingIntent)
                .setAutoCancel(true)
                .setSound(alarmUri)
                .setVibrate(longArrayOf(0, 800, 300, 800, 300, 800))
                .setFullScreenIntent(pendingIntent, true)
                .build()

            alarmNotification.flags = alarmNotification.flags or Notification.FLAG_INSISTENT
            notificationManager.notify(id.hashCode(), alarmNotification)
        }
    }
}
