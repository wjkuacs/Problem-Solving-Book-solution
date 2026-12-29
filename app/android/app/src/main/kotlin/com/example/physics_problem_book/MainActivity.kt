package com.example.physics_problem_book

import android.view.InputDevice
import android.view.KeyEvent
import android.view.MotionEvent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelName = "com.example.physics_problem_book/stylus"
    private var stylusChannel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        stylusChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
    }

    private fun isStylusDevice(device: InputDevice?): Boolean {
        if (device == null) return false
        if ((device.sources and InputDevice.SOURCE_STYLUS) != 0) return true
        val name = device.name.lowercase()
        return name.contains("stylus") ||
            name.contains("pen") ||
            name.contains("xiaomi") ||
            name.contains("mi pen") ||
            name.contains("focus")
    }

    private fun notifyToggle(source: String, code: Int, deviceName: String) {
        stylusChannel?.invokeMethod(
            "onStylusToggle",
            mapOf("source" to source, "code" to code, "device" to deviceName),
        )
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0) {
            val code = event.keyCode
            val device = event.device
            val deviceName = device?.name ?: "unknown"
            val fromStylus = isStylusDevice(device)

            val isStandardStylusKey =
                code == KeyEvent.KEYCODE_STYLUS_BUTTON_PRIMARY ||
                code == KeyEvent.KEYCODE_STYLUS_BUTTON_SECONDARY ||
                code == KeyEvent.KEYCODE_STYLUS_BUTTON_TERTIARY ||
                code == KeyEvent.KEYCODE_STYLUS_BUTTON_TAIL ||
                code == KeyEvent.KEYCODE_F20

            // Xiaomi Smart Pen / Focus Pen often maps barrel button or double-tap
            // to PageUp / PageDown or KEYCODE_BUTTON_1..3 from a Bluetooth pen device.
            val isVendorPenKey = fromStylus && (
                code == KeyEvent.KEYCODE_PAGE_UP ||
                code == KeyEvent.KEYCODE_PAGE_DOWN ||
                code == KeyEvent.KEYCODE_BUTTON_1 ||
                code == KeyEvent.KEYCODE_BUTTON_2 ||
                code == KeyEvent.KEYCODE_BUTTON_3 ||
                code == KeyEvent.KEYCODE_VOLUME_UP ||
                code == KeyEvent.KEYCODE_VOLUME_DOWN
            )

            if (isStandardStylusKey || isVendorPenKey) {
                notifyToggle("key", code, deviceName)
                return true
            }

            // Helpful diagnostic signal for any unrecognized stylus-device key
            if (fromStylus && code != KeyEvent.KEYCODE_BACK && code != KeyEvent.KEYCODE_HOME) {
                stylusChannel?.invokeMethod(
                    "onStylusDebug",
                    mapOf("source" to "key", "code" to code, "device" to deviceName),
                )
            }
        }
        return super.dispatchKeyEvent(event)
    }

    override fun dispatchGenericMotionEvent(event: MotionEvent): Boolean {
        if (event.actionMasked == MotionEvent.ACTION_BUTTON_PRESS) {
            val btn = event.actionButton
            if (btn == MotionEvent.BUTTON_STYLUS_PRIMARY ||
                btn == MotionEvent.BUTTON_STYLUS_SECONDARY
            ) {
                val deviceName = event.device?.name ?: "unknown"
                notifyToggle("motion", btn, deviceName)
                return true
            }
        }
        return super.dispatchGenericMotionEvent(event)
    }
}
