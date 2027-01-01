package com.snailog.journal

import android.content.Context
import android.net.ConnectivityManager
import com.google.mlkit.common.model.DownloadConditions
import com.google.mlkit.common.model.RemoteModelManager
import com.google.mlkit.vision.digitalink.recognition.DigitalInkRecognition
import com.google.mlkit.vision.digitalink.recognition.DigitalInkRecognitionModel
import com.google.mlkit.vision.digitalink.recognition.DigitalInkRecognitionModelIdentifier
import com.google.mlkit.vision.digitalink.recognition.DigitalInkRecognizer
import com.google.mlkit.vision.digitalink.recognition.DigitalInkRecognizerOptions
import com.google.mlkit.vision.digitalink.recognition.Ink
import com.google.mlkit.vision.digitalink.recognition.RecognitionContext
import com.google.mlkit.vision.digitalink.recognition.WritingArea
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Reads what was written by hand, on the phone itself: the ink doesn't go anywhere. A language
 * takes about 20 MB, fetched once; from then on it also works without internet.
 */
class HandReading(private val context: Context, messenger: BinaryMessenger) {
    private val models = RemoteModelManager.getInstance()

    /** The one that read last: making it takes a moment. */
    private var reader: Pair<String, DigitalInkRecognizer>? = null

    init {
        MethodChannel(messenger, "snailog/hand").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "model" -> model(call, result)
                    "fetch" -> fetch(call, result)
                    "read" -> read(call, result)
                    else -> result.notImplemented()
                }
            } catch (error: Exception) {
                result.error("failed", error.message, null)
            }
        }
    }

    /** Null where there's none for that language. */
    private fun modelOf(call: MethodCall): DigitalInkRecognitionModel? =
        DigitalInkRecognitionModelIdentifier.fromLanguageTag(call.argument<String>("tag")!!)
            ?.let { DigitalInkRecognitionModel.builder(it).build() }

    private fun model(call: MethodCall, result: MethodChannel.Result) {
        val model = modelOf(call) ?: return result.success("never")
        models.isModelDownloaded(model)
            .addOnSuccessListener { result.success(if (it) "here" else "missing") }
            .addOnFailureListener { result.error("failed", it.message, null) }
    }

    /** Without "now" only over Wi-Fi: nobody asked for it, and it isn't waited for either. */
    private fun fetch(call: MethodCall, result: MethodChannel.Result) {
        val model = modelOf(call) ?: return result.error("never", "Not this language", null)
        val now = call.argument<Boolean>("now") == true
        val conditions = DownloadConditions.Builder()
        if (!now) {
            val line = context.getSystemService(ConnectivityManager::class.java)
            if (line.activeNetwork == null || line.isActiveNetworkMetered) {
                return result.error("later", "Not over Wi-Fi now", null)
            }
            conditions.requireWifi()
        }
        models.download(model, conditions.build())
            .addOnSuccessListener { result.success(null) }
            .addOnFailureListener { result.error("failed", it.message, null) }
    }

    private fun read(call: MethodCall, result: MethodChannel.Result) {
        val tag = call.argument<String>("tag")!!
        val client = reader?.takeIf { it.first == tag }?.second ?: run {
            val model = modelOf(call) ?: return result.success(emptyList<String>())
            reader?.second?.close()
            DigitalInkRecognition.getClient(DigitalInkRecognizerOptions.builder(model).build())
                .also { reader = tag to it }
        }
        val ink = Ink.builder()
        for (points in call.argument<List<DoubleArray>>("strokes")!!) {
            val stroke = Ink.Stroke.builder()
            for (i in 0 until points.size / 2) {
                stroke.addPoint(Ink.Point.create(large(points[2 * i]), large(points[2 * i + 1])))
            }
            ink.addStroke(stroke.build())
        }
        val around = RecognitionContext.builder()
            .setPreContext(call.argument<String>("before")!!)
            .setWritingArea(
                WritingArea(
                    large(call.argument<Double>("wide")!!),
                    large(call.argument<Double>("high")!!),
                ),
            )
            .build()
        client.recognize(ink.build(), around)
            .addOnSuccessListener { found -> result.success(found.candidates.take(5).map { it.text }) }
            .addOnFailureListener { result.error("failed", it.message, null) }
    }

    /** From millimetres to about the dots of a screen, which is what it's used to. */
    private fun large(length: Double) = (length * 20).toFloat()
}
