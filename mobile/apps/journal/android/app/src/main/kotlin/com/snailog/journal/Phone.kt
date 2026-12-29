package com.snailog.journal

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.TimeZone

/** What only the phone knows: in which time zone it is; and its own page about our notifications. */
class Phone(private val activity: Activity, messenger: BinaryMessenger) {
    init {
        MethodChannel(messenger, "snailog/phone").setMethodCallHandler { call, result ->
            when (call.method) {
                "zone" -> result.success(TimeZone.getDefault().id)
                "notifications" -> try {
                    activity.startActivity(notifications())
                    result.success(null)
                } catch (error: Exception) {
                    result.error("failed", error.message, null)
                }
                else -> result.notImplemented()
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
