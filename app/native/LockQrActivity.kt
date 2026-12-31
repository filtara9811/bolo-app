package com.filipra.bolo

import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity

/** लॉक स्क्रीन के ऊपर सिर्फ़ QR — फ़ोन खोले बिना। बाकी ऐप यहाँ से नहीं खुलता। */
class LockQrActivity : FlutterActivity() {
    override fun getDartEntrypointFunctionName(): String = "lockMain"

    override fun getInitialRoute(): String = intent?.getStringExtra("route") ?: "/"

    override fun onCreate(savedInstanceState: Bundle?) {
        if (Build.VERSION.SDK_INT >= 27) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON)
        }
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        val lp = window.attributes
        lp.screenBrightness = 1f // QR साफ़ स्कैन हो
        window.attributes = lp
        super.onCreate(savedInstanceState)
    }
}
