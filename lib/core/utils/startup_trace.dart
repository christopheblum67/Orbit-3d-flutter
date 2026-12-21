import 'dart:async';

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

  static void mark(String name) {
    if (!_marked.add(name)) return;
    _last = name;
    logDiag('TRACE $name t=${_watch.elapsedMilliseconds}ms');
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
