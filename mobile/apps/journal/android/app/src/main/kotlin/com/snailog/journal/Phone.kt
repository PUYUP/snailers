package com.snailog.journal

import android.app.Activity
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Intent
import android.content.IntentFilter
import android.graphics.Rect
import android.net.ConnectivityManager
import android.net.Uri
import android.os.BatteryManager
import android.os.Build
import android.os.PowerManager
import android.os.StatFs
import android.provider.Settings
import com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.TimeZone
import kotlin.concurrent.thread

/**
 * What only the phone knows: in which time zone it is, whether its connection costs something; and
 * its own page about our notifications.
 */
class Phone(private val activity: Activity, messenger: BinaryMessenger) {
    init {
        MethodChannel(messenger, "snailog/phone").setMethodCallHandler { call, result ->
            when (call.method) {
                "zone" -> result.success(TimeZone.getDefault().id)
                "metered" -> result.success(
                    activity.getSystemService(ConnectivityManager::class.java).isActiveNetworkMetered,
                )
                "state" -> result.success(state())
                "notifications" -> try {
                    activity.startActivity(notifications())
                    result.success(null)
                } catch (error: Exception) {
                    result.error("failed", error.message, null)
                }
                "kinds" -> {
                    kinds(call.arguments())
                    result.success(null)
                }
                "bells" -> bells(result)
                "edges" -> {
                    edges(call.arguments())
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    /** How warm it is, how full its battery, and how much room it has left. */
    private fun state(): Map<String, Any?> {
        val battery = activity.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        val warmth = battery?.getIntExtra(BatteryManager.EXTRA_TEMPERATURE, 0) ?: 0
        val level = battery?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: -1
        val most = battery?.getIntExtra(BatteryManager.EXTRA_SCALE, 0) ?: 0
        return mapOf(
            "heat" to if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                activity.getSystemService(PowerManager::class.java).currentThermalStatus
            } else {
                null
            },
            "celsius" to if (warmth > 0) warmth / 10.0 else null,
            "battery" to if (level >= 0 && most > 0) level * 100 / most else null,
            "charging" to battery?.let { it.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) != 0 },
            "free" to try {
                StatFs(activity.filesDir.path).availableBytes
            } catch (error: IllegalArgumentException) {
                null
            },
        )
    }

    /**
     * The kinds of news, each with its own switch in the phone's settings. One that's there
     * already only gets its name again: how it rings is up to the phone's owner by then.
     */
    private fun kinds(kinds: List<Map<String, Any>>?) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O || kinds == null) return
        activity.getSystemService(NotificationManager::class.java).createNotificationChannels(
            kinds.map { kind ->
                val loud = kind["loud"] == true
                NotificationChannel(
                    kind["id"] as String,
                    kind["name"] as String,
                    if (loud) NotificationManager.IMPORTANCE_HIGH else NotificationManager.IMPORTANCE_DEFAULT,
                ).apply { enableVibration(loud) }
            },
        )
    }

    /**
     * Where a line can begin at the very side of the screen, left, top, right and bottom: that's
     * no swipe back there. Android lets that be for 200 dp of its height.
     */
    private fun edges(at: List<Int>?) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return
        activity.window.decorView.systemGestureExclusionRects =
            if (at?.size == 4) listOf(Rect(at[0], at[1], at[2], at[3])) else emptyList()
    }

    /**
     * The reminders are set again, as they are when the phone was off: an app that was closed by
     * force has lost them, and only the list of them is left.
     */
    private fun bells(result: MethodChannel.Result) {
        thread {
            val done = runCatching {
                ScheduledNotificationBootReceiver()
                    .onReceive(activity.applicationContext, Intent(Intent.ACTION_BOOT_COMPLETED))
            }
            activity.runOnUiThread {
                done.fold({ result.success(null) }, { result.error("failed", it.message, null) })
            }
        }
    }

    private fun notifications(): Intent =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName)
        } else {
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
                .setData(Uri.fromParts("package", activity.packageName, null))
        }
}
