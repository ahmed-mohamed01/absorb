// Fork-owned: lets text to speech give back the foreground it took through
// the book player's media session. See FORK_NOTES.md.
//
// Kept in the audioservice package (from a fork/ folder) to reach the
// package-private AudioService.instance without widening it.
package com.ryanheise.audioservice;

import androidx.core.app.ServiceCompat;

import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodChannel;

final class ForkTtsForeground {
    private ForkTtsForeground() {}

    static void register(BinaryMessenger messenger) {
        new MethodChannel(messenger, "absorb.fork/tts_foreground")
                .setMethodCallHandler((call, result) -> {
                    if (!"release".equals(call.method)) {
                        result.notImplemented();
                        return;
                    }
                    // Reading ended with no book loaded before it. Going idle
                    // only calls stopSelf, which leaves a bound service in
                    // the foreground with a stale "Reading aloud" card whose
                    // play button would start the last audiobook.
                    AudioService service = AudioService.instance;
                    if (service != null) {
                        ServiceCompat.stopForeground(service, ServiceCompat.STOP_FOREGROUND_REMOVE);
                    }
                    result.success(null);
                });
    }
}
