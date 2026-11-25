// Fork-owned: which Bluetooth output is playing and its delay (FORK_NOTES.md).
package com.barnabas.absorb

import android.content.Context
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.os.Build
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * "bluetoothOutput": the connected Bluetooth media output as
 * {name, address, latencyMs}, or null. The address may be partly masked by
 * Android; with the name it still tells one pair of earbuds from another.
 * latencyMs is Android's own figure for the music output (the one
 * `dumpsys media.audio_flinger` prints), -1 when the phone won't say.
 */
object ForkAudioRoute {
    private const val CHANNEL = "com.absorb.fork_audio_route"

    fun register(engine: FlutterEngine, context: Context) {
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method == "bluetoothOutput") {
                    result.success(
                        try { bluetoothOutput(context) } catch (_: Exception) { null }
                    )
                } else {
                    result.notImplemented()
                }
            }
    }

    private fun bluetoothOutput(context: Context): Map<String, Any?>? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return null
        val am = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val device = am.getDevices(AudioManager.GET_DEVICES_OUTPUTS).firstOrNull {
            it.type == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP ||
                (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                    it.type == AudioDeviceInfo.TYPE_BLE_HEADSET)
        } ?: return null
        val address = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) device.address else ""
        return mapOf(
            "name" to device.productName?.toString(),
            "address" to address,
            "latencyMs" to outputLatencyMs(am),
        )
    }

    // Not in the public SDK, but allowed to apps (unsupported-app-usage list)
    // and what AudioTrack itself uses for its latency. -1 if that ever changes.
    private fun outputLatencyMs(am: AudioManager): Int = try {
        AudioManager::class.java
            .getMethod("getOutputLatency", Int::class.javaPrimitiveType)
            .invoke(am, AudioManager.STREAM_MUSIC) as Int
    } catch (_: Throwable) {
        -1
    }
}
