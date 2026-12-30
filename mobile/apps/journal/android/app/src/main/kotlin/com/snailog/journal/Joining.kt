package com.snailog.journal

import android.content.ContentValues
import android.content.Context
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.util.Log
import androidx.annotation.RequiresApi
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.nio.ByteBuffer
import java.util.concurrent.Executors
import kotlin.math.max

/**
 * Puts the pieces of a video behind one another in one mp4, as they are: nothing is made anew, so
 * it's as fast as copying and as sharp as it was. From Android 10 on it's written into the gallery
 * itself; before that into a file, which the app then hands on.
 */
class Joining(private val context: Context, private val line: MethodChannel) {
    private val work = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    @Volatile
    private var stopped = false

    fun stop() {
        stopped = true
    }

    /** Answers whether it's in the gallery. */
    fun start(call: MethodCall, result: MethodChannel.Result) {
        val from = call.argument<List<String>>("from")!!
        val name = call.argument<String>("name")!!
        val to = call.argument<String>("to")!!
        stopped = false
        work.execute {
            try {
                val kept = Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q
                if (kept) {
                    intoGallery(from, name)
                } else {
                    write(from, MediaMuxer(to, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4))
                }
                main.post { result.success(kept) }
            } catch (error: Exception) {
                Log.w("Joining", error)
                val code = if (error is Stopped) "stopped" else "failed"
                main.post { result.error(code, error.message ?: error.toString(), null) }
            }
        }
    }

    @RequiresApi(Build.VERSION_CODES.Q)
    private fun intoGallery(from: List<String>, name: String) {
        val files = context.contentResolver
        val about = ContentValues().apply {
            put(MediaStore.Video.Media.DISPLAY_NAME, "$name.mp4")
            put(MediaStore.Video.Media.MIME_TYPE, "video/mp4")
            put(MediaStore.Video.Media.RELATIVE_PATH, "${Environment.DIRECTORY_MOVIES}/snailog")
            put(MediaStore.Video.Media.IS_PENDING, 1)
        }
        val place = MediaStore.Video.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        val video = files.insert(place, about) ?: error("The gallery takes nothing")
        try {
            files.openFileDescriptor(video, "rw")!!.use {
                write(
                    from,
                    MediaMuxer(it.fileDescriptor, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4),
                )
            }
            val done = ContentValues().apply { put(MediaStore.Video.Media.IS_PENDING, 0) }
            files.update(video, done, null, null)
        } catch (error: Exception) {
            files.delete(video, null, null)
            throw error
        }
    }

    private fun write(from: List<String>, muxer: MediaMuxer) {
        try {
            val pieces = from.mapNotNull { path -> Piece.of(path) }
            check(pieces.isNotEmpty()) { "Nothing of it can be read" }
            val first = pieces.first()
            val sound = pieces.firstNotNullOfOrNull { it.sound }
            muxer.setOrientationHint(first.turned)
            val picture = muxer.addTrack(first.picture)
            val heard = if (sound == null) -1 else muxer.addTrack(sound)
            muxer.start()
            val all = pieces.sumOf { it.lasts }.coerceAtLeast(1)
            val out = Out(muxer, picture, heard, sound, first.picture)
            var said = -1
            for (piece in pieces) {
                out.add(piece) { at ->
                    if (stopped) throw Stopped()
                    val percent = (at * 100 / all).toInt().coerceIn(0, 100)
                    if (percent != said) {
                        said = percent
                        main.post { line.invokeMethod("joined", percent) }
                    }
                }
            }
            muxer.stop()
        } finally {
            runCatching { muxer.release() }
        }
    }

    private class Stopped : Exception("stopped")

    /** What there is in one file. */
    private class Piece(
        val path: String,
        val picture: MediaFormat,
        val sound: MediaFormat?,
    ) {
        val turned = picture.number(MediaFormat.KEY_ROTATION, 0)
        val lasts = if (picture.containsKey(MediaFormat.KEY_DURATION)) {
            picture.getLong(MediaFormat.KEY_DURATION)
        } else {
            0
        }

        companion object {
            /** Null for one that can't be read: the others are still worth keeping. */
            fun of(path: String): Piece? {
                val reader = MediaExtractor()
                return try {
                    reader.setDataSource(path)
                    val tracks = (0 until reader.trackCount).map { reader.getTrackFormat(it) }
                    tracks.find { it.isA("video/") }?.let { Piece(path, it, tracks.find { one -> one.isA("audio/") }) }
                } catch (error: Exception) {
                    Log.w("Joining", "$path: $error")
                    null
                } finally {
                    reader.release()
                }
            }
        }
    }

    private class Out(
        private val muxer: MediaMuxer,
        private val picture: Int,
        private val heard: Int,
        private val sound: MediaFormat?,
        private val known: MediaFormat,
    ) {
        private val info = MediaCodec.BufferInfo()
        private var room = ByteBuffer.allocateDirect(1 shl 20)
        private var begins = 0L
        private val last = longArrayOf(-1, -1)
        private val silence by lazy { silenceLike(sound!!) }

        fun add(piece: Piece, tell: (Long) -> Unit) {
            val reader = MediaExtractor()
            try {
                reader.setDataSource(piece.path)
                val tracks = (0 until reader.trackCount).associateWith { reader.getTrackFormat(it) }
                val seen = tracks.entries.first { it.value.isA("video/") }
                val sounds = tracks.entries.find { it.value.isA("audio/") }
                reader.selectTrack(seen.key)
                sounds?.let { reader.selectTrack(it.key) }
                // Recorded in another way: each picture to begin at says how by itself.
                val how = listOf("csd-0", "csd-1").mapNotNull { seen.value.getByteBuffer(it) }
                val same = how == listOf("csd-0", "csd-1").mapNotNull { known.getByteBuffer(it) }
                val rate = sound?.number(MediaFormat.KEY_SAMPLE_RATE, 44_100) ?: 44_100
                val step = 1024 * 1_000_000L / rate
                var (from, ends, quiet) = listOf(-1L, 0L, 0L)
                while (reader.sampleTrackIndex >= 0) {
                    val isPicture = reader.sampleTrackIndex == seen.key
                    if (from < 0) from = reader.sampleTime
                    val at = max(0, reader.sampleTime - from)
                    val key = reader.sampleFlags and MediaExtractor.SAMPLE_FLAG_SYNC != 0
                    val size = read(reader)
                    if (isPicture && heard >= 0 && sounds == null) {
                        while (quiet <= at) {
                            put(heard, 1, ByteBuffer.wrap(silence), silence.size, begins + quiet, true)
                            quiet += step
                        }
                    }
                    if (isPicture && key && !same) {
                        val whole = ByteBuffer.allocateDirect(how.sumOf { it.remaining() } + size)
                        how.forEach { whole.put(it.duplicate()) }
                        whole.put(room)
                        whole.flip()
                        put(picture, 0, whole, whole.remaining(), begins + at, true)
                    } else {
                        put(if (isPicture) picture else heard, if (isPicture) 0 else 1, room, size, begins + at, key)
                    }
                    ends = max(ends, at + if (isPicture) 33_333 else step)
                    tell(begins + at)
                    reader.advance()
                }
                begins += max(ends, quiet)
            } finally {
                reader.release()
            }
        }

        private fun read(reader: MediaExtractor): Int {
            val size = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) reader.sampleSize.toInt() else 4 shl 20
            if (room.capacity() < size) room = ByteBuffer.allocateDirect(size + (size shr 1))
            room.clear()
            val got = reader.readSampleData(room, 0)
            room.position(0).limit(max(0, got))
            return max(0, got)
        }

        private fun put(track: Int, which: Int, what: ByteBuffer, size: Int, at: Long, key: Boolean) {
            if (track < 0 || size == 0) return
            // Each has to be later than the one before it.
            last[which] = max(at, last[which] + 1)
            info.set(0, size, last[which], if (key) MediaCodec.BUFFER_FLAG_KEY_FRAME else 0)
            muxer.writeSampleData(track, what, info)
        }

        /** A moment of nothing, made the way the phone makes its sound. */
        private fun silenceLike(sound: MediaFormat): ByteArray {
            val type = sound.getString(MediaFormat.KEY_MIME)!!
            val channels = sound.number(MediaFormat.KEY_CHANNEL_COUNT, 1)
            val rate = sound.number(MediaFormat.KEY_SAMPLE_RATE, 44_100)
            val format = MediaFormat.createAudioFormat(type, rate, channels)
            format.setInteger(MediaFormat.KEY_AAC_PROFILE, MediaCodecInfo.CodecProfileLevel.AACObjectLC)
            format.setInteger(MediaFormat.KEY_BIT_RATE, 32_000 * channels)
            val codec = MediaCodec.createEncoderByType(type)
            try {
                codec.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
                codec.start()
                var (sent, got) = listOf(0, 0)
                repeat(500) {
                    val into = codec.dequeueInputBuffer(5_000)
                    if (into >= 0) {
                        val space = codec.getInputBuffer(into)!!
                        val much = minOf(space.capacity(), 1024 * 2 * channels)
                        space.put(ByteArray(much))
                        codec.queueInputBuffer(into, 0, much, sent++ * 1024L * 1_000_000 / rate, 0)
                    }
                    val out = codec.dequeueOutputBuffer(info, 5_000)
                    if (out >= 0) {
                        val config = info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0
                        val frame = ByteArray(info.size)
                        codec.getOutputBuffer(out)!!.apply { position(info.offset) }.get(frame)
                        codec.releaseOutputBuffer(out, false)
                        // The first few still begin.
                        if (!config && info.size > 0 && ++got > 4) return frame
                    }
                }
                error("No silence")
            } finally {
                runCatching { codec.stop() }
                codec.release()
            }
        }
    }
}

private fun MediaFormat.isA(what: String) = getString(MediaFormat.KEY_MIME)?.startsWith(what) == true

private fun MediaFormat.number(key: String, otherwise: Int) = if (containsKey(key)) getInteger(key) else otherwise
