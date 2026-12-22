import 'dart:async';
import 'dart:ui' show FrameTiming;

import 'package:flutter/scheduler.dart';
import 'package:orbit_3d_flutter/core/utils/app_log.dart';

/// Repères de démarrage : temps écoulé depuis le lancement du moteur Dart,
/// journalisé une seule fois par repère (`TRACE nom t=…ms`). Sert à mesurer
/// chaque étape d'un démarrage à froid sans rien changer au comportement.
class StartupTrace {
  StartupTrace._();

  static final Stopwatch _watch = Stopwatch()..start();
  static final Set<String> _marked = <String>{};
  static String _last = '-';
  static Timer? _stallTimer;
  static int _lastTickMs = 0;
  static bool _framesWatched = false;

  static void mark(String name) {
    if (!_marked.add(name)) return;
    _last = name;
    logDiag('TRACE $name t=${_watch.elapsedMilliseconds}ms');
  }

  /// Journalise les images lentes (>= 250 ms) : la part « construction »
  /// (fil Dart) et la part « rastérisation » (GPU) disent d'où vient un gel.
  static void watchFrames() {
    if (_framesWatched) return;
    _framesWatched = true;
    SchedulerBinding.instance.addTimingsCallback((List<FrameTiming> timings) {
      for (final timing in timings) {
        if (timing.totalSpan.inMilliseconds < 250) continue;
        logDiag(
          'FRAME total=${timing.totalSpan.inMilliseconds}ms '
          'build=${timing.buildDuration.inMilliseconds}ms '
          'raster=${timing.rasterDuration.inMilliseconds}ms '
          'since=$_last t=${_watch.elapsedMilliseconds}ms',
        );
      }
    });
  }

  /// Détecte les gels du fil principal Dart : un minuteur de 50 ms qui
  /// s'exécute avec plus de 300 ms de retard est journalisé (`STALL`), avec le
  /// dernier repère connu. Sans cela, un calcul synchrone de plusieurs secondes
  /// est indiscernable d'une attente de base de données dans les journaux.
  static void watchStalls() {
    if (_stallTimer != null) return;
    _lastTickMs = _watch.elapsedMilliseconds;
    _stallTimer = Timer.periodic(const Duration(milliseconds: 50), (_) {
      final now = _watch.elapsedMilliseconds;
      final gap = now - _lastTickMs;
      _lastTickMs = now;
      if (gap > 350) {
        logDiag('STALL ms=$gap since=$_last t=${now}ms');
      }
    });
  }
}
