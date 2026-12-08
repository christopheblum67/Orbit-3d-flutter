import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Ordre de chargement des grilles VOD / séries : 1) jaquette du catalogue,
/// 2) badges (note, affinité), 3) jaquette de secours Xtream / TMDB.
///
/// Les requêtes réseau des étages 2 et 3 attendent ce délai ; une tuile qui
/// quitte l'écran entre-temps (navigation rapide entre catégories) annule son
/// provider autoDispose et n'émet donc aucune requête.
class StagedLoad {
  StagedLoad._();

  static const Duration badges = Duration(milliseconds: 300);
  static const Duration fallbackPoster = Duration(milliseconds: 800);

  /// Retourne `false` si le provider a été libéré pendant l'attente.
  static Future<bool> wait(Ref ref, Duration delay) async {
    await Future<void>.delayed(delay);
    return ref.mounted;
  }
}
