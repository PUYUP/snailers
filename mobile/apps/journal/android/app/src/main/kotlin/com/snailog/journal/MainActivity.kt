package com.snailog.journal

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        ThingsInPhoto(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        Film(this, flutterEngine.dartExecutor.binaryMessenger)
        Footage(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        Phone(this, flutterEngine.dartExecutor.binaryMessenger)
        Recording(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        HandReading(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
    }
}
