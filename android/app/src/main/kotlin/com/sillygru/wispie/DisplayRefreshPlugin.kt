package com.sillygru.wispie

import android.os.Build
import android.view.Display
import android.view.Window
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result

/** Best-effort refresh hints, avoiding potentially disruptive sub-60 mode switches. */
class DisplayRefreshPlugin : MethodCallHandler {
    private val channelName = "wispie/display_refresh"
    private var window: Window? = null

    fun initialize(flutterEngine: FlutterEngine, activity: MainActivity) {
        this.window = activity.window
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: Result) {
        when (call.method) {
            "setPreferredRefreshRate" -> {
                val hz = (call.argument<Double>("hz") ?: (call.argument<Int>("hz")?.toDouble())) ?: 60.0
                setPreferred(hz)
                result.success(null)
            }
            "clearPreferredRefreshRate" -> {
                clearPreferred()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun setPreferred(hz: Double) {
        val w = window ?: return
        try {
            val display = displayOf(w) ?: return
            val target = if (hz < 60.0) 60.0 else hz
            val current = display.mode
            val sameSize = display.supportedModes.filter {
                it.physicalWidth == current.physicalWidth && it.physicalHeight == current.physicalHeight
            }
            val best = when {
                target <= 60.5 ->
                    sameSize.filter { it.refreshRate >= 59.5f }.minByOrNull { it.refreshRate }
                target >= 119.5 ->
                    sameSize.filter { it.refreshRate <= 120.5f }.maxByOrNull { it.refreshRate }
                else -> sameSize.minByOrNull { kotlin.math.abs(it.refreshRate - target.toFloat()) }
            } ?: sameSize.maxByOrNull { it.refreshRate }
            if (best == null) return

            val params = w.attributes
            params.preferredDisplayModeId = 0
            params.preferredRefreshRate = best.refreshRate
            w.attributes = params
        } catch (_: Exception) {
            // Best effort.
        }
    }

    private fun clearPreferred() {
        val w = window ?: return
        try {
            val params = w.attributes
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                params.preferredDisplayModeId = 0
            }
            params.preferredRefreshRate = 0f
            w.attributes = params
        } catch (_: Exception) {
            // Best effort.
        }
    }

    private fun displayOf(w: Window): Display? = try {
        w.decorView.display
    } catch (_: Exception) {
        null
    }

    fun cleanup() {
        clearPreferred()
    }
}
