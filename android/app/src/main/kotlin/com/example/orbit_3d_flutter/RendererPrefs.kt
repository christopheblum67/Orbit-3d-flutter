package com.example.orbit_3d_flutter

import android.content.Context

/**
 * Choix du moteur de rendu (Skia ou Impeller), enregistré par le diagnostic
 * (Dart) et lu par [MainActivity] avant la création du moteur Flutter : les
 * réglages Dart (Hive) ne sont pas lisibles à ce stade.
 */
object RendererPrefs {
    const val SKIA = "skia"
    const val IMPELLER = "impeller"

    private const val FILE = "orbit_runtime"
    private const val KEY = "renderer"

    fun stored(context: Context): String? {
        val value = context.getSharedPreferences(FILE, Context.MODE_PRIVATE).getString(KEY, null)
        return if (value == SKIA || value == IMPELLER) value else null
    }

    fun store(context: Context, engine: String): Boolean {
        if (engine != SKIA && engine != IMPELLER) return false
        return context.getSharedPreferences(FILE, Context.MODE_PRIVATE)
            .edit()
            .putString(KEY, engine)
            .commit()
    }
}
