package com.example.readaloud

import android.content.ActivityNotFoundException
import android.content.Intent
import android.provider.Settings
import android.speech.tts.TextToSpeech
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : AudioServiceActivity() {
    private val channelName = "readaloud/system"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "openInstallVoiceData" -> result.success(openInstallVoiceData())
                    "openTtsSettings" -> result.success(openTtsSettings())
                    "openSystemSettings" -> result.success(openSystemSettings())
                    else -> result.notImplemented()
                }
            }
    }

    private fun launch(intent: Intent): Boolean {
        return try {
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            startActivity(intent)
            true
        } catch (e: ActivityNotFoundException) {
            false
        } catch (e: SecurityException) {
            false
        }
    }

    private fun openInstallVoiceData(): String {
        val candidates = listOf(
            "install" to Intent(TextToSpeech.Engine.ACTION_INSTALL_TTS_DATA),
            "tts_settings" to Intent("com.android.settings.TTS_SETTINGS"),
            "settings" to Intent(Settings.ACTION_SETTINGS)
        )
        for ((label, intent) in candidates) {
            if (launch(intent)) return label
        }
        return "unavailable"
    }

    private fun openTtsSettings(): String {
        val candidates = listOf(
            "tts_settings" to Intent("com.android.settings.TTS_SETTINGS"),
            "settings" to Intent(Settings.ACTION_SETTINGS)
        )
        for ((label, intent) in candidates) {
            if (launch(intent)) return label
        }
        return "unavailable"
    }

    private fun openSystemSettings(): String {
        return if (launch(Intent(Settings.ACTION_SETTINGS))) "settings" else "unavailable"
    }
}
