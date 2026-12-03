package com.example.orbit_3d_flutter

import android.app.Activity
import android.content.Intent
import android.media.tv.TvContract
import android.media.tv.TvInputManager
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Pont Dart <-> natif : entrées physiques de la TV (HDMI, composite…).
 *
 * Méthodes (MethodChannel « orbit/tv_inputs ») :
 *  - `list`   : entrées passthrough, liste de {id, label}.
 *  - `launch` : bascule la TV sur l'entrée {id}.
 */
object TvInputChannel {
    private const val CHANNEL = "orbit/tv_inputs"

    @Volatile private var channel: MethodChannel? = null

    fun register(engine: FlutterEngine, activity: Activity) {
        val ch = MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
        channel = ch
        ch.setMethodCallHandler { call, result ->
            val manager = activity.getSystemService(TvInputManager::class.java)
            when (call.method) {
                "list" -> {
                    if (manager == null) {
                        result.success(emptyList<Map<String, String>>())
                        return@setMethodCallHandler
                    }
                    try {
                        val inputs = manager.tvInputList
                            .filter { it.isPassthroughInput }
                            .map {
                                mapOf(
                                    "id" to it.id,
                                    "label" to (it.loadCustomLabel(activity)
                                        ?: it.loadLabel(activity)).toString(),
                                )
                            }
                        result.success(inputs)
                    } catch (error: Exception) {
                        result.success(emptyList<Map<String, String>>())
                    }
                }
                "launch" -> {
                    val id = call.argument<String>("id")
                    if (id == null) {
                        result.error("invalid_id", "Input id is required", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val uri = TvContract.buildChannelUriForPassthroughInput(id)
                        activity.startActivity(Intent(Intent.ACTION_VIEW, uri))
                        result.success(true)
                    } catch (error: Exception) {
                        result.error("launch_failed", error.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    fun detach() {
        channel?.setMethodCallHandler(null)
        channel = null
    }
}
