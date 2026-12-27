import 'dart:async';
import 'dart:io';

import 'package:orbit_3d_flutter/core/utils/app_log.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Parcours du stockage de l'application, journalisé une fois par lancement
/// (`STORAGE tree …`, `STORAGE file …`).
///
/// Sert à localiser l'espace occupé : sans accès `run-as` (APK non débogable),
/// `dumpsys diskstats` ne donne qu'un total (2,9 Go de données mesurés sur la
/// TV pour ≈ 0,6 Go identifiés).
class StorageAudit {
  StorageAudit._();

  static bool _started = false;

  /// Lance le parcours après [delay] : il ne doit pas concurrencer le
  /// démarrage. Sans effet au-delà du premier appel ; ne lève jamais.
  static void logTreeSoon({Duration delay = const Duration(seconds: 25)}) {
    if (_started) return;
    _started = true;
    unawaited(Future<void>.delayed(delay, _logTree));
  }

  static Future<void> _logTree() async {
    try {
      final roots = <Directory>{};
      final support = await getApplicationSupportDirectory();
      roots.add(support.parent);
      final external = await getExternalStorageDirectory();
      if (external != null) roots.add(external);
      for (final root in roots) {
        for (final line in await describe(root)) {
          logDiag(line);
        }
      }
    } catch (_) {
      // Diagnostic seulement.
    }
  }

  /// Lignes de journal décrivant [root] : dossiers de plus de [minBytes]
  /// jusqu'à [maxDepth] niveaux, puis les plus gros fichiers.
  static Future<List<String>> describe(
    Directory root, {
    int maxDepth = 4,
    int minBytes = 5 * 1024 * 1024,
    int topFiles = 12,
  }) async {
    final files = <({String path, int size})>[];
    final tree = await _walk(root, files);
    final lines = <String>[
      'STORAGE tree ${_mb(tree.bytes)} Mo ${tree.files} fichiers ${root.path}',
    ];
    void emit(_Node node, String prefix, int depth) {
      for (final child in node.dirs
        ..sort((a, b) => b.bytes.compareTo(a.bytes))) {
        if (child.bytes < minBytes) continue;
        final path = prefix.isEmpty ? child.name : '$prefix/${child.name}';
        lines.add(
          'STORAGE tree ${_mb(child.bytes)} Mo ${child.files} fichiers $path',
        );
        if (depth < maxDepth) emit(child, path, depth + 1);
      }
    }

    emit(tree, '', 1);
    files.sort((a, b) => b.size.compareTo(a.size));
    for (final file in files.take(topFiles)) {
      if (file.size < minBytes) break;
      lines.add(
        'STORAGE file ${_mb(file.size)} Mo '
        '${p.relative(file.path, from: root.path)}',
      );
    }
    return lines;
  }

  static String _mb(int bytes) => (bytes / 1048576).toStringAsFixed(1);

  static Future<_Node> _walk(
    Directory dir,
    List<({String path, int size})> files,
  ) async {
    final node = _Node(p.basename(dir.path));
    var seen = 0;
    try {
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is File) {
          final size = await entity.length();
          node.bytes += size;
          node.files++;
          files.add((path: entity.path, size: size));
          // Seuls les gros fichiers comptent : la liste reste courte.
          if (files.length > 2000) {
            files.sort((a, b) => b.size.compareTo(a.size));
            files.removeRange(100, files.length);
          }
        } else if (entity is Directory) {
          final child = await _walk(entity, files);
          node.dirs.add(child);
          node.bytes += child.bytes;
          node.files += child.files;
        }
        // Cède la main : des dizaines de milliers de fichiers (cache d'images).
        if (++seen % 300 == 0) await Future<void>.delayed(Duration.zero);
      }
    } catch (_) {
      // Dossier illisible ou supprimé pendant le parcours : on garde le reste.
    }
    return node;
  }
}

class _Node {
  _Node(this.name);

  final String name;
  int bytes = 0;
  int files = 0;
  final List<_Node> dirs = [];
}
