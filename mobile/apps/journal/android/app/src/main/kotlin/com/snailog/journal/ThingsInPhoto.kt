package com.snailog.journal

import android.content.Context
import android.graphics.Bitmap
import com.google.android.gms.common.moduleinstall.InstallStatusListener
import com.google.android.gms.common.moduleinstall.ModuleInstall
import com.google.android.gms.common.moduleinstall.ModuleInstallRequest
import com.google.android.gms.common.moduleinstall.ModuleInstallStatusUpdate.InstallState
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.segmentation.subject.SubjectSegmentation
import com.google.mlkit.vision.segmentation.subject.SubjectSegmenter
import com.google.mlkit.vision.segmentation.subject.SubjectSegmenterOptions
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.nio.ByteBuffer

/**
 * Cuts the things out of a photo, each on its own, without the photo leaving the phone.
 * The first time, Google Play services fetches the model for it ("downloading" is told).
 */
class ThingsInPhoto(private val context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "snailog/things_in_photo")

    init {
        channel.setMethodCallHandler { call, result ->
            if (call.method != "find") return@setMethodCallHandler result.notImplemented()
            try {
                val width = call.argument<Int>("width")!!
                val height = call.argument<Int>("height")!!
                val photo = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
                photo.copyPixelsFromBuffer(ByteBuffer.wrap(call.argument<ByteArray>("pixels")!!))
                find(photo, Once(result))
            } catch (error: Exception) {
                result.error("failed", error.message, null)
            }
        }
    }

    /** An answer may be given only once; a listener can be called more often. */
    private class Once(private val result: MethodChannel.Result) {
        private var given = false

        fun success(value: Any) {
            if (!given) result.success(value)
            given = true
        }

        fun error(message: String?) {
            if (!given) result.error("failed", message, null)
            given = true
        }
    }

    private fun find(photo: Bitmap, answer: Once) {
        val each = SubjectSegmenterOptions.SubjectResultOptions.Builder().enableSubjectBitmap().build()
        val segmenter = SubjectSegmentation.getClient(
            SubjectSegmenterOptions.Builder().enableMultipleSubjects(each).build(),
        )
        val modules = ModuleInstall.getClient(context)
        val listener = object : InstallStatusListener {
            override fun onInstallStatusUpdated(
                update: com.google.android.gms.common.moduleinstall.ModuleInstallStatusUpdate,
            ) {
                when (update.installState) {
                    InstallState.STATE_COMPLETED -> {
                        modules.unregisterListener(this)
                        cut(segmenter, photo, answer)
                    }
                    InstallState.STATE_FAILED, InstallState.STATE_CANCELED -> {
                        modules.unregisterListener(this)
                        segmenter.close()
                        answer.error("The model wasn't installed: ${update.errorCode}")
                    }
                }
            }
        }
        val request = ModuleInstallRequest.newBuilder().addApi(segmenter).setListener(listener).build()
        modules.installModules(request)
            .addOnSuccessListener { response ->
                if (response.areModulesAlreadyInstalled()) {
                    modules.unregisterListener(listener)
                    cut(segmenter, photo, answer)
                } else {
                    channel.invokeMethod("downloading", null)
                }
            }
            .addOnFailureListener { error ->
                segmenter.close()
                answer.error(error.message)
            }
    }

    private fun cut(segmenter: SubjectSegmenter, photo: Bitmap, answer: Once) {
        segmenter.process(InputImage.fromBitmap(photo, 0))
            .addOnSuccessListener { found ->
                try {
                    answer.success(
                        found.subjects.mapNotNull { subject ->
                            val bitmap = subject.bitmap ?: return@mapNotNull null
                            val pixels = ByteBuffer.allocate(bitmap.byteCount)
                            bitmap.copyPixelsToBuffer(pixels)
                            mapOf(
                                "x" to subject.startX,
                                "y" to subject.startY,
                                "width" to bitmap.width,
                                "height" to bitmap.height,
                                "pixels" to pixels.array(),
                            )
                        },
                    )
                } catch (error: Exception) {
                    answer.error(error.message)
                }
            }
            .addOnFailureListener { error -> answer.error(error.message) }
            .addOnCompleteListener { segmenter.close() }
    }
}
