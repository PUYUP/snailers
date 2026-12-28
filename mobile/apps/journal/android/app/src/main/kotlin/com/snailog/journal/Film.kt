package com.snailog.journal

import android.app.Activity
import android.media.Image
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.media.MediaMuxer
import android.view.WindowManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec

/**
 * Puts pictures one after the other into an mp4 (H.264, no sound), on the phone itself. One film
 * at a time: "start", then "frame" for each picture or "again" for the same one, then "finish";
 * or "cancel". Every call is answered once it's done, away from the main thread.
 */
class Film(private val activity: Activity, messenger: BinaryMessenger) {
    private var reel: Reel? = null

    init {
        MethodChannel(
            messenger,
            "snailog/film",
            StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue(),
        ).setMethodCallHandler { call, result ->
            try {
                if (!done(call)) return@setMethodCallHandler result.notImplemented()
                result.success(null)
            } catch (error: Exception) {
                drop()
                result.error("failed", error.message ?: error.toString(), null)
            }
        }
    }

    private fun done(call: MethodCall): Boolean {
        when (call.method) {
            "start" -> {
                drop()
                reel = Reel(
                    call.argument<String>("path")!!,
                    call.argument<Int>("width")!!,
                    call.argument<Int>("height")!!,
                    call.argument<Int>("rate")!!,
                    call.argument<Int>("bits")!!,
                )
                awake(true)
            }
            "frame" -> reel!!.add(call.argument<ByteArray>("pixels")!!)
            "again" -> reel!!.again()
            "finish" -> {
                reel!!.finish()
                drop()
            }
            "cancel" -> drop()
            else -> return false
        }
        return true
    }

    private fun drop() {
        val old = reel ?: return
        reel = null
        old.close()
        awake(false)
    }

    /** The screen going dark would stop the drawing. */
    private fun awake(on: Boolean) = activity.runOnUiThread {
        if (on) {
            activity.window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        } else {
            activity.window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        }
    }
}

private class Reel(
    path: String,
    private val width: Int,
    private val height: Int,
    private val rate: Int,
    bits: Int,
) {
    private val muxer = MediaMuxer(path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
    private val codec = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
    private val info = MediaCodec.BufferInfo()
    private val row = ByteArray(width)
    private var last: ByteArray? = null
    private var count = 0L
    private var track = -1

    init {
        val format = MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, width, height)
        format.setInteger(
            MediaFormat.KEY_COLOR_FORMAT,
            MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible,
        )
        format.setInteger(MediaFormat.KEY_BIT_RATE, bits)
        format.setInteger(MediaFormat.KEY_FRAME_RATE, rate)
        format.setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
        format.setInteger(MediaFormat.KEY_COLOR_STANDARD, MediaFormat.COLOR_STANDARD_BT709)
        format.setInteger(MediaFormat.KEY_COLOR_RANGE, MediaFormat.COLOR_RANGE_LIMITED)
        format.setInteger(MediaFormat.KEY_COLOR_TRANSFER, MediaFormat.COLOR_TRANSFER_SDR_VIDEO)
        try {
            codec.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            codec.start()
        } catch (error: Exception) {
            close()
            throw error
        }
    }

    fun add(pixels: ByteArray) {
        require(pixels.size == width * height * 4) { "Not a picture of $width by $height" }
        last = pixels
        again()
    }

    fun again() {
        val index = room()
        fill(codec.getInputImage(index)!!, last!!)
        codec.queueInputBuffer(index, 0, width * height * 3 / 2, count++ * 1_000_000 / rate, 0)
        drain(false)
    }

    fun finish() {
        val at = count * 1_000_000 / rate
        codec.queueInputBuffer(room(), 0, 0, at, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
        drain(true)
        muxer.stop()
    }

    fun close() {
        // Whatever state it's in: all that's left is to let go of it.
        runCatching { codec.stop() }
        runCatching { codec.release() }
        runCatching { muxer.release() }
    }

    /** A place for the next picture, once the encoder has one. */
    private fun room(): Int {
        repeat(500) {
            val index = codec.dequeueInputBuffer(10_000)
            if (index >= 0) return index
            drain(false)
        }
        error("The encoder takes no more pictures")
    }

    private fun drain(toTheEnd: Boolean) {
        var waited = 0
        while (true) {
            val index = codec.dequeueOutputBuffer(info, if (toTheEnd) 10_000 else 0)
            if (index == MediaCodec.INFO_TRY_AGAIN_LATER) {
                if (!toTheEnd) return
                check(++waited < 500) { "The encoder doesn't finish" }
            } else if (index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                track = muxer.addTrack(codec.outputFormat)
                muxer.start()
            } else if (index >= 0) {
                val config = info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0
                if (!config && info.size > 0) {
                    muxer.writeSampleData(track, codec.getOutputBuffer(index)!!, info)
                }
                codec.releaseOutputBuffer(index, false)
                if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) return
            }
        }
    }

    /** From red, green, blue to light and colour (BT.709), the colour for each four dots. */
    private fun fill(image: Image, pixels: ByteArray) {
        val (light, blue, red) = image.planes
        val lightBuffer = light.buffer
        for (y in 0 until height) {
            var from = y * width * 4
            for (x in 0 until width) {
                val r = pixels[from].toInt() and 255
                val g = pixels[from + 1].toInt() and 255
                val b = pixels[from + 2].toInt() and 255
                row[x] = (((11966 * r + 40254 * g + 4064 * b + 32768) shr 16) + 16).toByte()
                from += 4
            }
            if (light.pixelStride == 1) {
                lightBuffer.position(y * light.rowStride)
                lightBuffer.put(row, 0, width)
            } else {
                for (x in 0 until width) {
                    lightBuffer.put(y * light.rowStride + x * light.pixelStride, row[x])
                }
            }
        }
        val (blueBuffer, redBuffer) = blue.buffer to red.buffer
        for (y in 0 until height / 2) {
            for (x in 0 until width / 2) {
                val a = (y * 2 * width + x * 2) * 4
                val c = a + width * 4
                val r = sum(pixels, a, c)
                val g = sum(pixels, a + 1, c + 1)
                val b = sum(pixels, a + 2, c + 2)
                // Of four together, so two bits more to take off.
                val cb = ((-6596 * r - 22189 * g + 28784 * b + 131072) shr 18) + 128
                val cr = ((28784 * r - 26145 * g - 2639 * b + 131072) shr 18) + 128
                blueBuffer.put(y * blue.rowStride + x * blue.pixelStride, cb.toByte())
                redBuffer.put(y * red.rowStride + x * red.pixelStride, cr.toByte())
            }
        }
    }

    private fun sum(pixels: ByteArray, a: Int, c: Int): Int =
        (pixels[a].toInt() and 255) + (pixels[a + 4].toInt() and 255) +
            (pixels[c].toInt() and 255) + (pixels[c + 4].toInt() and 255)
}
