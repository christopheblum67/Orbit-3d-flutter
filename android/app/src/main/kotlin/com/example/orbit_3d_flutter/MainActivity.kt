package com.example.orbit_3d_flutter

import android.app.ActivityManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.media.AudioManager
import android.os.Build
import android.os.Bundle
import android.view.KeyEvent
import android.webkit.CookieManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterShellArgs
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        if (isTvDevice()) {
            setTheme(R.style.TVTheme)
        } else {
            setTheme(R.style.NormalTheme)
        }
        super.onCreate(savedInstanceState)
    }

    /**
     * Moteur de rendu : Skia ou Impeller, choisi au diagnostic (Dart enregistre
     * le choix via `HardwareChannel.setRenderer`, lu ici avant la création du
     * moteur). Sans choix enregistré, même règle que le profil Eco du
     * diagnostic : Skia sous 3 Go de RAM, Impeller ailleurs.
     *
     * Mesuré sur la TCL (2 Go, 60 Hz) avec SurfaceFlinger (`dumpsys
     * SurfaceFlinger --latency`), défilement D-pad des Films : Impeller
     * ≈ 25 fps, Skia ≈ 30 fps, première image 0,7 s contre 1,8 s.
     */
    override fun getFlutterShellArgs(): FlutterShellArgs {
        val args = super.getFlutterShellArgs()
        val engine = RendererPrefs.stored(this) ?: defaultRenderer()
        activeRenderer = engine
        if (engine == RendererPrefs.SKIA) {
            args.add("--enable-impeller=false")
        }
        return args
    }

    private fun defaultRenderer(): String {
        val activityManager = getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        val memoryInfo = ActivityManager.MemoryInfo()
        activityManager.getMemoryInfo(memoryInfo)
        val totalMb = memoryInfo.totalMem / (1024 * 1024)
        return if (activityManager.isLowRamDevice || totalMb < 3072) {
            RendererPrefs.SKIA
        } else {
            RendererPrefs.IMPELLER
        }
    }

    companion object {
        /** Moteur avec lequel ce processus a démarré (lu par le diagnostic). */
        @Volatile
        var activeRenderer: String = RendererPrefs.IMPELLER
    }

    private fun isTvDevice(): Boolean {
        val uiMode = resources.configuration.uiMode and Configuration.UI_MODE_TYPE_MASK
        return uiMode == Configuration.UI_MODE_TYPE_TELEVISION
            || (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK))
    }

    @Deprecated("External players return their playback result through this callback")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (!ExternalPlayerChannel.onActivityResult(requestCode, resultCode, data)) {
            super.onActivityResult(requestCode, resultCode, data)
        }
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        val handled = super.dispatchKeyEvent(event)
        if (event.action == KeyEvent.ACTION_DOWN &&
            packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK) &&
            (event.keyCode == KeyEvent.KEYCODE_VOLUME_UP ||
                event.keyCode == KeyEvent.KEYCODE_VOLUME_DOWN ||
                event.keyCode == KeyEvent.KEYCODE_VOLUME_MUTE ||
                event.keyCode == KeyEvent.KEYCODE_MUTE)
        ) {
            val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            audio.adjustSuggestedStreamVolume(
                AudioManager.ADJUST_SAME,
                AudioManager.USE_DEFAULT_STREAM_TYPE,
                AudioManager.FLAG_SHOW_UI,
            )
        }
        return handled
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        AppLogChannel.register(flutterEngine, this)
        NightFocusChannel.register(flutterEngine, this)
        PlayerConfigChannel.register(flutterEngine, this)
        ExternalPlayerChannel.register(flutterEngine, this)
        HardwareChannel.register(flutterEngine, this)
        ProfilePinChannel.register(flutterEngine)
        PipChannel.register(flutterEngine, this)
        PlaybackServiceChannel.register(flutterEngine, this)
        UpdateChannel.register(flutterEngine, this)
        RestartChannel.register(flutterEngine, this)
        AppExitChannel.register(flutterEngine, this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "orbit/cloudflare_cookies")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getCookies" -> {
                        val url = call.argument<String>("url")
                        if (url == null) {
                            result.error("invalid_url", "URL is required", null)
                        } else {
                            result.success(CookieManager.getInstance().getCookie(url))
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /**
     * Détache les MethodChannel natifs avant que l'engine ne soit détruit.
     *
     * Doit s'exécuter **avant** `super.onDestroy()` : c'est là que
     * `FlutterActivityAndFragmentDelegate.onDetach()` détruit le `FlutterEngine`
     * (`shouldDestroyEngineWithHost()` vaut `true`, l'engine étant créé par
     * l'Activity — aucun `provideFlutterEngine` ni `FlutterEngineCache` ici).
     *
     * Chaque `detach()` retire son handler du binaryMessenger et libère sa
     * référence statique au MethodChannel. Sans cet appel, les singletons
     * `object` retiendraient le messenger de l'engine et, via les handlers
     * enregistrés, l'Activity/le Context capturé : une Activity détruite
     * resterait atteignable depuis une racine statique jusqu'à la fin du
     * processus.
     *
     * Comportement inchangé : les canaux sont ré-enregistrés à l'identique au
     * prochain `configureFlutterEngine`, et après destruction de l'engine il
     * n'existe plus de côté Dart pour appeler ces canaux.
     */
    override fun onDestroy() {
        AppLogChannel.detach()
        NightFocusChannel.detach()
        PlayerConfigChannel.detach()
        HardwareChannel.detach()
        PipChannel.detach()
        RestartChannel.detach()
        AppExitChannel.detach()
        super.onDestroy()
    }
}
