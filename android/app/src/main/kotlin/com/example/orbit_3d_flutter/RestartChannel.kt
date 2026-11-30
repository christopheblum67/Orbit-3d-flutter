package com.example.orbit_3d_flutter

import android.app.Activity
import android.content.Intent
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Pont Dart <-> natif : redémarrage de l'application.
 *
 * Méthode (MethodChannel « orbit/restart ») :
 *  - `restartApp` : recrée l'Activity et son FlutterEngine.
 */
object RestartChannel {
    private const val CHANNEL = "orbit/restart"

    @Volatile private var channel: MethodChannel? = null

    fun register(engine: FlutterEngine, activity: Activity) {
        val ch = MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
        channel = ch
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "restartApp" -> {
                    try {
                        restartApplication(activity)
                        result.success(true)
                    } catch (error: Exception) {
                        result.error("restart_failed", "Activity restart failed", null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun restartApplication(activity: Activity) {
        activity.intent = Intent(activity, MainActivity::class.java)
        activity.recreate()
    }

    fun detach() {
        channel?.setMethodCallHandler(null)
        channel = null
    }
}