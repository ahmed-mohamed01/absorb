// Fork-owned: haptic feedback for the fork's haptics settings (FORK_NOTES.md).
package com.barnabas.absorb

import android.app.Activity
import android.media.AudioAttributes
import android.os.Build
import android.os.VibrationAttributes
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.provider.Settings
import android.view.HapticFeedbackConstants
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Plays one haptic by what it is for (`kind`) at a `level`:
 * - "standard": the system's own effect, View.performHapticFeedback with
 *   Android's action constant, exactly as Android's own controls play it.
 * - "light" / "strong": the matching Composition primitive (tick or click)
 *   scaled down or played at full strength, where the phone has them;
 *   otherwise the standard effect.
 * Both honour the system's Touch feedback switch.
 */
object ForkHaptics {
    private const val CHANNEL = "com.absorb.fork_haptics"

    fun register(engine: FlutterEngine, activity: Activity) {
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method == "play") {
                    play(
                        activity,
                        call.argument<String>("kind") ?: "click",
                        call.argument<String>("level") ?: "standard",
                    )
                    result.success(null)
                } else if (call.method == "levelsSupported") {
                    result.success(levelsSupported(activity))
                } else {
                    result.notImplemented()
                }
            }
    }

    private fun play(activity: Activity, kind: String, level: String) {
        if (level != "standard" && Build.VERSION.SDK_INT >= Build.VERSION_CODES.R &&
            playPrimitive(activity, kind, if (level == "light") 0.35f else 1f)
        ) return
        activity.window?.decorView?.performHapticFeedback(constant(kind))
    }

    /** Android's action constant for [kind], with the platform's fallback on older versions. */
    private fun constant(kind: String): Int {
        val u = Build.VERSION.SDK_INT >= 34 // Android 14 constants
        return when (kind) {
            "tick" -> HapticFeedbackConstants.CLOCK_TICK
            "segmentTick" -> if (u) HapticFeedbackConstants.SEGMENT_TICK else HapticFeedbackConstants.CLOCK_TICK
            "frequentTick" -> if (u) HapticFeedbackConstants.SEGMENT_FREQUENT_TICK else HapticFeedbackConstants.CLOCK_TICK
            "toggleOn" -> if (u) HapticFeedbackConstants.TOGGLE_ON else HapticFeedbackConstants.CLOCK_TICK
            "toggleOff" -> if (u) HapticFeedbackConstants.TOGGLE_OFF else HapticFeedbackConstants.CLOCK_TICK
            "threshold" -> if (u) HapticFeedbackConstants.GESTURE_THRESHOLD_ACTIVATE else HapticFeedbackConstants.CONTEXT_CLICK
            "thresholdOff" -> if (u) HapticFeedbackConstants.GESTURE_THRESHOLD_DEACTIVATE else HapticFeedbackConstants.CLOCK_TICK
            "keyboardTap" -> HapticFeedbackConstants.KEYBOARD_TAP
            "contextClick" -> HapticFeedbackConstants.CONTEXT_CLICK
            "longPress" -> HapticFeedbackConstants.LONG_PRESS
            "confirm" -> if (Build.VERSION.SDK_INT >= 30) HapticFeedbackConstants.CONFIRM else HapticFeedbackConstants.VIRTUAL_KEY
            "reject" -> if (Build.VERSION.SDK_INT >= 30) HapticFeedbackConstants.REJECT else HapticFeedbackConstants.LONG_PRESS
            else -> HapticFeedbackConstants.VIRTUAL_KEY // "click"
        }
    }

    private fun playPrimitive(activity: Activity, kind: String, scale: Float): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return false
        // The system's Touch feedback switch, which performHapticFeedback honours itself.
        if (Settings.System.getInt(activity.contentResolver, Settings.System.HAPTIC_FEEDBACK_ENABLED, 1) == 0) return true
        val vibrator = vibrator(activity) ?: return false
        val primitive = when (kind) {
            "tick", "segmentTick", "toggleOff", "thresholdOff" -> VibrationEffect.Composition.PRIMITIVE_TICK
            "frequentTick" -> VibrationEffect.Composition.PRIMITIVE_LOW_TICK
            else -> VibrationEffect.Composition.PRIMITIVE_CLICK
        }
        if (!vibrator.areAllPrimitivesSupported(primitive)) return false
        val effect = VibrationEffect.startComposition().addPrimitive(primitive, scale).compose()
        if (Build.VERSION.SDK_INT >= 33) {
            vibrator.vibrate(effect, VibrationAttributes.createForUsage(VibrationAttributes.USAGE_TOUCH))
        } else {
            @Suppress("DEPRECATION")
            vibrator.vibrate(
                effect,
                AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION).build(),
            )
        }
        return true
    }

    /** Whether Light and Strong differ from Standard here: they need scalable primitives. */
    private fun levelsSupported(activity: Activity): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return false
        val vibrator = vibrator(activity) ?: return false
        return vibrator.areAllPrimitivesSupported(
            VibrationEffect.Composition.PRIMITIVE_TICK,
            VibrationEffect.Composition.PRIMITIVE_LOW_TICK,
            VibrationEffect.Composition.PRIMITIVE_CLICK,
        )
    }

    private fun vibrator(activity: Activity): Vibrator? =
        if (Build.VERSION.SDK_INT >= 31) {
            activity.getSystemService(VibratorManager::class.java)?.defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            activity.getSystemService(Vibrator::class.java)
        }
}
