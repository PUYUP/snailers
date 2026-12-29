package com.snailog.journal

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.BatteryManager
import android.os.Build
import android.os.IBinder
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Lets the phone go on listening with its screen off, or while another app is on it: someone
 * journals for an hour, and answers a message in between. The sound itself is recorded by the app
 * (`sound_recorder.dart`); this only says so to the phone and to its owner.
 */
class Recording(private val context: Context, messenger: BinaryMessenger) {
    init {
        MethodChannel(messenger, "snailog/recording").setMethodCallHandler { call, result ->
            when (call.method) {
                "on" -> try {
                    val service = Intent(context, RecordingService::class.java)
                        .putExtra("title", call.argument<String>("title"))
                        .putExtra("text", call.argument<String>("text"))
                        .putExtra("channel", call.argument<String>("channel"))
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        context.startForegroundService(service)
                    } else {
                        context.startService(service)
                    }
                    result.success(null)
                } catch (error: Exception) {
                    // Not from behind another app: it's only heard while this one is on the screen.
                    result.error("failed", error.message, null)
                }
                "off" -> {
                    context.stopService(Intent(context, RecordingService::class.java))
                    result.success(null)
                }
                "battery" -> result.success(
                    context.getSystemService(BatteryManager::class.java)
                        .getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY),
                )
                else -> result.notImplemented()
            }
        }
    }
}

class RecordingService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        try {
            val notification = notification(intent)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                startForeground(ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE)
            } else {
                startForeground(ID, notification)
            }
        } catch (error: Exception) {
            stopSelf()
        }
        // Without the app there's nothing that listens, so it isn't started again by itself.
        return START_NOT_STICKY
    }

    /** The app was swiped away, and the recording ended with it. */
    override fun onTaskRemoved(rootIntent: Intent?) = stopSelf()

    private fun notification(intent: Intent?): Notification {
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel(
                    CHANNEL,
                    intent?.getStringExtra("channel") ?: "Recording",
                    NotificationManager.IMPORTANCE_LOW,
                ).apply { setShowBadge(false) },
            )
            Notification.Builder(this, CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this).setPriority(Notification.PRIORITY_LOW)
        }
        val back = packageManager.getLaunchIntentForPackage(packageName)?.let {
            PendingIntent.getActivity(this, 0, it, PendingIntent.FLAG_IMMUTABLE)
        }
        return builder
            .setSmallIcon(R.drawable.ic_notification)
            .setColor(getColor(R.color.snail))
            .setContentTitle(intent?.getStringExtra("title"))
            .setContentText(intent?.getStringExtra("text"))
            .setContentIntent(back)
            .setOngoing(true)
            .setShowWhen(true)
            .setUsesChronometer(false)
            .build()
    }

    private companion object {
        const val ID = 4701
        const val CHANNEL = "recording"
    }
}
