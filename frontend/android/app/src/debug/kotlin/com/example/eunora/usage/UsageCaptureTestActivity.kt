package com.example.eunora.usage

import android.app.Activity
import android.os.Bundle
import android.widget.FrameLayout

/** Visible app UID for native platform tests; excluded from release builds. */
class UsageCaptureTestActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContentView(FrameLayout(this))
    }
}
