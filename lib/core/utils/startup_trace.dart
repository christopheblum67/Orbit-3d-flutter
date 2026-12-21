import 'package:orbit_3d_flutter/core/utils/app_log.dart';

/// Repères de démarrage : temps écoulé depuis le lancement du moteur Dart,
/// journalisé une seule fois par repère (`TRACE nom t=…ms`). Sert à mesurer
/// chaque étape d'un démarrage à froid sans rien changer au comportement.
class StartupTrace {
  StartupTrace._();

  static final Stopwatch _watch = Stopwatch()..start();
  static final Set<String> _marked = <String>{};

  static void mark(String name) {
    if (!_marked.add(name)) return;
    logDiag('TRACE $name t=${_watch.elapsedMilliseconds}ms');
  }
}
