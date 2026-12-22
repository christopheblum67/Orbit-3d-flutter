import 'dart:async';

import 'package:hive/hive.dart';
import 'package:meta/meta.dart';
import 'package:orbit_3d_flutter/core/utils/app_log.dart';
import 'package:orbit_3d_flutter/core/utils/logger_service.dart';

/// Boîte Hive partagée par les caches TMDB, OMDb et TVmaze.
///
/// Une boîte Hive non paresseuse est lue et analysée **en entier dans l'isolat
/// de l'interface** à l'ouverture. Mesuré sur la TV : 5 s pour 19 Mo
/// (5 600 entrées), qui gelaient l'écran Films juste après l'affichage des
/// premières jaquettes, parce que la première tuile construisait le service
/// TMDB. D'où : une seule ouverture partagée, lancée au démarrage, et un
/// élagage des entrées expirées.
class MetadataCacheBox {
  MetadataCacheBox._();

  static const String name = 'metadata_cache';

  static const Duration _detailTtl = Duration(hours: 24);
  static const Duration _lightTtl = Duration(days: 30);
  static const Duration _negativeLightTtl = Duration(days: 7);

  static Future<Box?>? _opening;

  /// Ouvre la boîte une seule fois, quel que soit le nombre de services qui la
  /// demandent. Renvoie `null` si elle ne peut pas être ouverte : les caches
  /// restent alors simplement inactifs.
  static Future<Box?> open() {
    final pending = _opening;
    if (pending == null) return _opening = _open();
    return pending.then((box) {
      if (box != null && box.isOpen) return box;
      // Fermée depuis (réinitialisation de l'application, tests).
      _opening = null;
      return open();
    });
  }

  static Future<Box?> _open() async {
    try {
      if (Hive.isBoxOpen(name)) return Hive.box(name);
      final watch = Stopwatch()..start();
      final box = await Hive.openBox(name);
      logDiag(
        'HIVE open $name ms=${watch.elapsedMilliseconds} '
        'entries=${box.length}',
      );
      unawaited(prune(box));
      return box;
    } catch (error) {
      LoggerService.instance
          .error('Cache métadonnées indisponible : ${error.runtimeType}');
      _opening = null;
      return null;
    }
  }

  static Duration _ttlFor(Object? key, Map<dynamic, dynamic> entry) {
    final text = key.toString();
    if (text.startsWith('tmdb:grid:') || text.startsWith('tmdb:gridTv:')) {
      final data = entry['data'];
      return data is Map && data.isEmpty ? _negativeLightTtl : _lightTtl;
    }
    return _detailTtl;
  }

  /// Supprime les entrées dont la durée de vie est dépassée.
  ///
  /// Ces entrées ne servent plus : à la lecture elles sont de toute façon
  /// ignorées puis refaites. Mais sans lecture elles restaient indéfiniment et
  /// alourdissaient chaque ouverture. Les suppressions se font par lots, pour
  /// ne pas bloquer l'interface, puis la boîte est compactée afin que la
  /// prochaine ouverture ne relise pas les entrées supprimées.
  @visibleForTesting
  static Future<int> prune(Box box, {int? nowMs}) async {
    final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    final expired = <dynamic>[];
    for (final key in box.keys) {
      final entry = box.get(key);
      if (entry is! Map) continue;
      final fetchedAt = entry['fetchedAt'];
      if (fetchedAt is! int) continue;
      if (now - fetchedAt > _ttlFor(key, entry).inMilliseconds) {
        expired.add(key);
      }
    }
    if (expired.isEmpty) return 0;

    const slice = 200;
    for (var start = 0; start < expired.length; start += slice) {
      if (!box.isOpen) return start;
      await box.deleteAll(expired.skip(start).take(slice));
      await Future<void>.delayed(Duration.zero);
    }
    if (box.isOpen && expired.length >= slice) await box.compact();
    logDiag(
      'HIVE prune $name expirees=${expired.length} restantes=${box.length}',
    );
    return expired.length;
  }
}
