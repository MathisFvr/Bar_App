package com.mathisfvr.bar_app

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        EventChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            COMPASS_CHANNEL,
        ).setStreamHandler(CompassStreamHandler(this))
    }

    companion object {
        private const val COMPASS_CHANNEL = "com.mathisfvr.bar_app/compass"
    }
}
