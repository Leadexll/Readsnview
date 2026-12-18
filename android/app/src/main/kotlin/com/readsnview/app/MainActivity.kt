package com.readsnview.app

import android.app.ActivityManager
import android.content.ActivityNotFoundException
import android.content.Intent
import android.os.Build
import android.provider.Settings
import android.speech.tts.TextToSpeech
import androidx.annotation.RequiresApi
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : AudioServiceActivity() {
    private val channelName = "readsnview/system"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "openInstallVoiceData" -> result.success(openInstallVoiceData())
                    "openTtsSettings" -> result.success(openTtsSettings())
                    "openSystemSettings" -> result.success(openSystemSettings())
                    "getHistoricalExitReasons" -> result.success(getHistoricalExitReasons())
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

    @RequiresApi(Build.VERSION_CODES.R)
    private fun getHistoricalExitReasons(): List<Map<String, String>> {
        val am = getSystemService(ACTIVITY_SERVICE) as ActivityManager
        val reasons = mutableListOf<Map<String, String>>()
        try {
            val list = am.getHistoricalProcessExitReasons(null, 0, 5)
            for (info in list) {
                reasons.add(mapOf(
                    "pid" to info.pid.toString(),
                    "processName" to (info.processName ?: "unknown"),
                    "reason" to info.reason.toString(),
                    "description" to (info.description ?: ""),
                    "status" to info.status.toString(),
                    "importance" to info.importance.toString(),
                    "timestamp" to (if (info.timestamp > 0) info.timestamp.toString() else "0")
                ))
            }
        } catch (e: Exception) {
            reasons.add(mapOf(
                "error" to e.toString()
            ))
        }
        return reasons
    }
}
