package com.example.orbit_3d_flutter

import android.content.Context
import android.media.tv.TvContract
import android.media.tv.TvView
import android.view.View
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

/**
 * Vue native affichant une entrée physique de la TV (HDMI…) dans une tuile
 * multi-vidéo. Paramètres de création : `id` (entrée), `volume` (0..1).
 */
class TvInputViewFactory : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        val params = args as? Map<*, *>
        return TvInputPlatformView(
            context,
            params?.get("id") as? String,
            (params?.get("volume") as? Number)?.toFloat() ?: 0f,
        )
    }
}

private class TvInputPlatformView(
    context: Context,
    inputId: String?,
    volume: Float,
) : PlatformView {
    private val tvView = TvView(context)

    init {
        tvView.setStreamVolume(volume)
        if (inputId != null) {
            tvView.post {
                try {
                    tvView.tune(inputId, TvContract.buildChannelUriForPassthroughInput(inputId))
                } catch (_: Exception) {
                }
            }
        }
    }

    override fun getView(): View = tvView

    override fun dispose() {
        try {
            tvView.reset()
        } catch (_: Exception) {
        }
    }
}
