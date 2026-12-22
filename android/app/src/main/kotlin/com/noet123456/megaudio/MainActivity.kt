package com.noet123456.megaudio

import android.content.Context
import android.media.AudioDeviceInfo
import android.media.AudioManager
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : AudioServiceActivity() {

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // --- Home-screen widget bridge (lib/services/widget_service.dart) ---
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "megaudio/widget")
            .setMethodCallHandler { call, result ->
                val prefs = getSharedPreferences(
                    MegaudioWidgetProvider.PREFS,
                    Context.MODE_PRIVATE
                )
                when (call.method) {
                    "update" -> {
                        prefs.edit()
                            .putString("title", call.argument<String>("title") ?: "")
                            .putString("artist", call.argument<String>("artist") ?: "")
                            .putString("cover", call.argument<String>("coverPath") ?: "")
                            .putBoolean("playing", call.argument<Boolean>("playing") ?: false)
                            .putLong("pos", (call.argument<Number>("positionMs") ?: 0).toLong())
                            .putLong("dur", (call.argument<Number>("durationMs") ?: 0).toLong())
                            .putBoolean("light", call.argument<Boolean>("isLight") ?: false)
                            .apply()
                        MegaudioWidgetProvider.updateAll(this)
                        result.success(true)
                    }
                    "clear" -> {
                        prefs.edit().clear().apply()
                        MegaudioWidgetProvider.updateAll(this)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }

        // --- Audio output devices (DAC detection) ---
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "megaudio/audio")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "outputs" -> result.success(audioOutputs())
                    else -> result.notImplemented()
                }
            }
    }

    /**
     * Connected output devices as reported by the platform. The DSP screen can
     * pin playback to one of these routes (best-effort; the Android policy may
     * override it). The 3.5mm and 4.4mm jacks are reported as one wired route.
     */
    private fun audioOutputs(): List<Map<String, Any?>> {
        val devices = ArrayList<Map<String, Any?>>()
        val seen = HashSet<String>()
        try {
            val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            for (d in am.getDevices(AudioManager.GET_DEVICES_OUTPUTS)) {
                if (!d.isSink) continue
                // SCO is the call/voice link; media belongs on A2DP. Listing it
                // would duplicate the same headset with worse quality.
                if (d.type == AudioDeviceInfo.TYPE_BLUETOOTH_SCO) continue
                val typeName = when (d.type) {
                    AudioDeviceInfo.TYPE_USB_HEADSET,
                    AudioDeviceInfo.TYPE_USB_DEVICE,
                    AudioDeviceInfo.TYPE_USB_ACCESSORY -> "USB DAC"
                    AudioDeviceInfo.TYPE_WIRED_HEADPHONES,
                    AudioDeviceInfo.TYPE_WIRED_HEADSET -> "Có dây (3.5/4.4)"
                    AudioDeviceInfo.TYPE_BLUETOOTH_A2DP,
                    AudioDeviceInfo.TYPE_BLUETOOTH_SCO -> "Bluetooth"
                    AudioDeviceInfo.TYPE_BUILTIN_SPEAKER -> "Loa trong"
                    AudioDeviceInfo.TYPE_BUILTIN_EARPIECE -> "Loa thoại"
                    AudioDeviceInfo.TYPE_HDMI,
                    AudioDeviceInfo.TYPE_HDMI_ARC,
                    AudioDeviceInfo.TYPE_HDMI_EARC -> "HDMI"
                    else -> "Khác"
                }
                val isDac = d.type == AudioDeviceInfo.TYPE_USB_HEADSET ||
                    d.type == AudioDeviceInfo.TYPE_USB_DEVICE ||
                    d.type == AudioDeviceInfo.TYPE_USB_ACCESSORY
                val name = d.productName?.toString() ?: "Thiết bị"
                // Some DACs expose several USB interfaces with the same name;
                // keep one entry so the picker does not show duplicates.
                if (!seen.add("$typeName|$name")) continue
                devices.add(
                    mapOf(
                        "id" to d.id,
                        "name" to name,
                        "type" to typeName,
                        "isDac" to isDac,
                        "maxSampleRate" to (d.sampleRates.maxOrNull() ?: 0)
                    )
                )
            }
        } catch (_: Throwable) {
        }
        return devices
    }
}
