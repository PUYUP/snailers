package com.snailog.journal

import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.os.Build
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.io.File
import kotlin.math.max

/** Pictures out of the videos people recorded of their journaling, off the main thread. */
class Footage(messenger: BinaryMessenger) {
    init {
        MethodChannel(
            messenger,
            "snailog/footage",
            StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue(),
        ).setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "still" -> {
                        still(
                            call.argument<String>("from")!!,
                            call.argument<Number>("at")!!.toLong(),
                            call.argument<Int>("side")!!,
                            File(call.argument<String>("to")!!),
                        )
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (error: Exception) {
                result.error("failed", error.message, null)
            }
        }
    }

    /** How it looked [at] milliseconds, its longest side [side], as a JPEG. */
    private fun still(from: String, at: Long, side: Int, to: File) {
        val reader = MediaMetadataRetriever()
        try {
            reader.setDataSource(from)
            val picture = reader.getFrameAtTime(at * 1000, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
                ?: throw IllegalStateException("no picture in it")
            val longest = max(picture.width, picture.height)
            val small = if (longest <= side) {
                picture
            } else {
                Bitmap.createScaledBitmap(
                    picture,
                    picture.width * side / longest,
                    picture.height * side / longest,
                    true,
                )
            }
            val fresh = File("${to.path}.new")
            fresh.outputStream().use { small.compress(Bitmap.CompressFormat.JPEG, 85, it) }
            if (!fresh.renameTo(to)) throw IllegalStateException("not kept")
        } finally {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) reader.close() else reader.release()
        }
    }
}
