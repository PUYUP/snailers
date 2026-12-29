package com.snailog.journal

import android.app.Activity
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Intent
import android.net.ConnectivityManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.TimeZone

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
                else -> result.notImplemented()
            }
        }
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

    private fun notifications(): Intent =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName)
        } else {
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
                .setData(Uri.fromParts("package", activity.packageName, null))
        }
}
