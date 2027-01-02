package com.snailog.journal

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ImageFormat
import android.graphics.Matrix
import android.graphics.Rect
import android.graphics.YuvImage
import android.media.Image
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaCodecList
import android.media.MediaExtractor
import android.media.MediaFormat
import java.io.ByteArrayOutputStream

/** One picture out of a video without the chip for video: a decoder that's only software opens it. */
object LightStill {
    /** How many times it's looked whether the picture is there, [WAIT] microseconds each. */
    private const val LOOKS = 200
    private const val WAIT = 10_000L

    /** The whole picture nearest to [at] microseconds, upright. */
    fun of(path: String, at: Long): Bitmap {
        val film = MediaExtractor()
        try {
            film.setDataSource(path)
            val track = (0 until film.trackCount).first {
                film.getTrackFormat(it).getString(MediaFormat.KEY_MIME)!!.startsWith("video/")
            }
            val format = film.getTrackFormat(track)
            film.selectTrack(track)
            film.seekTo(at, MediaExtractor.SEEK_TO_CLOSEST_SYNC)
            val turned = if (format.containsKey(MediaFormat.KEY_ROTATION)) {
                format.getInteger(MediaFormat.KEY_ROTATION)
            } else {
                0
            }
            val picture = first(film, format)
            if (turned == 0) return picture
            val turn = Matrix().apply { postRotate(turned.toFloat()) }
            return Bitmap.createBitmap(picture, 0, 0, picture.width, picture.height, turn, true)
        } finally {
            film.release()
        }
    }

    private fun first(film: MediaExtractor, format: MediaFormat): Bitmap {
        val reader = MediaCodec.createByCodecName(software(format.getString(MediaFormat.KEY_MIME)!!))
        try {
            format.setInteger(
                MediaFormat.KEY_COLOR_FORMAT,
                MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible,
            )
            reader.configure(format, null, null, 0)
            reader.start()
            val about = MediaCodec.BufferInfo()
            var fed = false
            repeat(LOOKS) {
                if (!fed) {
                    val slot = reader.dequeueInputBuffer(WAIT)
                    if (slot >= 0) {
                        // Only this one: it's whole by itself, and nothing behind it is needed.
                        val size = film.readSampleData(reader.getInputBuffer(slot)!!, 0)
                        check(size > 0) { "nothing there" }
                        reader.queueInputBuffer(
                            slot, 0, size, film.sampleTime, MediaCodec.BUFFER_FLAG_END_OF_STREAM,
                        )
                        fed = true
                    }
                }
                val out = reader.dequeueOutputBuffer(about, WAIT)
                if (out >= 0) {
                    check(about.size > 0) { "no picture came" }
                    val seen = reader.outputFormat
                    val narrow = !seen.containsKey(MediaFormat.KEY_COLOR_RANGE) ||
                        seen.getInteger(MediaFormat.KEY_COLOR_RANGE) != MediaFormat.COLOR_RANGE_FULL
                    return reader.getOutputImage(out)!!.use { drawn(it, narrow) }
                }
            }
            throw IllegalStateException("it took too long")
        } finally {
            reader.release()
        }
    }

    private fun software(mime: String): String =
        MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos.first { codec ->
            !codec.isEncoder &&
                (codec.name.startsWith("c2.android.") || codec.name.startsWith("OMX.google.")) &&
                codec.supportedTypes.any { it.equals(mime, ignoreCase = true) }
        }.name

    /** A video's black is 16 and its white 235 ([narrow]); in a JPEG they're 0 and 255. */
    private fun drawn(image: Image, narrow: Boolean): Bitmap {
        val seen = image.cropRect
        // Chroma is half as wide and high: an odd edge has none of its own.
        val (width, height) = Pair(seen.width() / 2 * 2, seen.height() / 2 * 2)
        val all = ByteArray(width * height * 3 / 2)
        val bright = ByteArray(256) { if (narrow) wide((it - 16) * 255 / 219) else it.toByte() }
        val hue = ByteArray(256) { if (narrow) wide(128 + (it - 128) * 255 / 224) else it.toByte() }
        var at = 0
        val light = image.planes[0]
        for (y in 0 until height) {
            val row = (seen.top + y) * light.rowStride + seen.left * light.pixelStride
            for (x in 0 until width) {
                all[at++] = bright[light.buffer.get(row + x * light.pixelStride).toInt() and 0xFF]
            }
        }
        val (blue, red) = Pair(image.planes[1], image.planes[2])
        for (y in seen.top / 2 until (seen.top + height) / 2) {
            for (x in seen.left / 2 until (seen.left + width) / 2) {
                // NV21 has red first.
                all[at++] = hue[red.buffer.get(y * red.rowStride + x * red.pixelStride).toInt() and 0xFF]
                all[at++] = hue[blue.buffer.get(y * blue.rowStride + x * blue.pixelStride).toInt() and 0xFF]
            }
        }
        val jpeg = ByteArrayOutputStream()
        YuvImage(all, ImageFormat.NV21, width, height, null)
            .compressToJpeg(Rect(0, 0, width, height), 95, jpeg)
        return BitmapFactory.decodeByteArray(jpeg.toByteArray(), 0, jpeg.size())
    }

    private fun wide(value: Int): Byte = value.coerceIn(0, 255).toByte()
}
