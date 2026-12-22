import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:orbit_3d_flutter/core/utils/app_log.dart';

/// Observateur de providers qui alimente le tampon de [StartupTrace] : à
/// chaque gel (`STALL`) il permet de voir quels providers se sont mis à jour
/// juste avant et juste après, donc d'encadrer le calcul qui bloque.
base class StartupProviderObserver extends ProviderObserver {
  @override
  void didAddProvider(ProviderObserverContext context, Object? value) =>
      StartupTrace.note('add ${_label(context)}');

  @override
  void didUpdateProvider(
    ProviderObserverContext context,
    Object? previousValue,
    Object? newValue,
  ) =>
      StartupTrace.note('upd ${_label(context)}');

  @override
  void didDisposeProvider(ProviderObserverContext context) =>
      StartupTrace.note('del ${_label(context)}');

  String _label(ProviderObserverContext context) {
    final text = context.provider.toString();
    return text.length <= 90 ? text : text.substring(0, 90);
  }
}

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
  static final List<(int, String)> _notes = <(int, String)>[];

  /// Garde les derniers événements (providers…) pour les ressortir au gel.
  static void note(String text) {
    _notes.add((_watch.elapsedMilliseconds, text));
    if (_notes.length > 400) _notes.removeRange(0, 200);
  }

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
        if (gap > 1000) _dumpNotes(now - gap);
      }
    });
  }

  /// Événements notés autour d'un gel : les 12 derniers avant son début, puis
  /// tout ce qui s'est produit pendant et après.
  static void _dumpNotes(int stallStartMs) {
    final before = _notes.where((n) => n.$1 <= stallStartMs).toList();
    final after = _notes.where((n) => n.$1 > stallStartMs).toList();
    final lead = before.length > 12 ? before.sublist(before.length - 12) : before;
    for (final n in lead) {
      logDiag('STALLCTX before t=${n.$1} ${n.$2}');
    }
    for (final n in after.take(30)) {
      logDiag('STALLCTX during/after t=${n.$1} ${n.$2}');
    }
  }
}
