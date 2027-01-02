package com.snailog.journal

import android.content.Context
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.os.Build
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.io.File
import kotlin.math.max

/**
 * What's done with the videos people recorded of their journaling, off the main thread: pictures out
 * of them, and one file of all their pieces ([Joining]).
 */
class Footage(context: Context, messenger: BinaryMessenger) {
    init {
        val line = MethodChannel(
            messenger,
            "snailog/footage",
            StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue(),
        )
        val joining = Joining(context, line)
        line.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "still" -> {
                        still(
                            call.argument<String>("from")!!,
                            call.argument<Number>("at")!!.toLong(),
                            call.argument<Int>("side")!!,
                            call.argument<Boolean>("exact") == true,
                            call.argument<Boolean>("light") == true,
                            File(call.argument<String>("to")!!),
                        )
                        result.success(null)
                    }
                    "join" -> joining.start(call, result)
                    "stop" -> {
                        joining.stop()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (error: Exception) {
                result.error("failed", error.message, null)
            }
        }
    }

    /**
     * How it looked [at] milliseconds, its longest side [side], as a JPEG. Not [exact]: near it, which
     * is much faster. [light] while the camera records: some phones take the chip for video for this
     * (`media.stagefright.thumbnail.prefer_hw_codecs`), and what's being recorded stands still then.
     */
    private fun still(from: String, at: Long, side: Int, exact: Boolean, light: Boolean, to: File) {
        if (light && !from.startsWith("http")) {
            try {
                return keep(LightStill.of(from, at * 1000), side, to)
            } catch (error: Exception) {
                Log.w("Footage", "no light still: $error")
            }
        }
        val reader = MediaMetadataRetriever()
        try {
            // Not on this phone: from where it's kept.
            if (from.startsWith("http")) reader.setDataSource(from, emptyMap()) else reader.setDataSource(from)
            val how = if (exact) {
                MediaMetadataRetriever.OPTION_CLOSEST
            } else {
                MediaMetadataRetriever.OPTION_CLOSEST_SYNC
            }
            val picture = reader.getFrameAtTime(at * 1000, how)
                ?: reader.getFrameAtTime(at * 1000, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
                ?: throw IllegalStateException("no picture in it")
            keep(picture, side, to)
        } finally {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) reader.close() else reader.release()
        }
    }

    private fun keep(picture: Bitmap, side: Int, to: File) {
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
    }
}
