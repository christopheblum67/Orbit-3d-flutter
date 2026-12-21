import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:orbit_3d_flutter/core/utils/safe_async.dart';
import 'package:path_provider/path_provider.dart';

/// Un poster de l'aperçu : juste de quoi dessiner une carte avant que le
/// catalogue complet ne soit chargé.
class CatalogPreviewItem {
  const CatalogPreviewItem({
    required this.id,
    required this.title,
    required this.imageUrl,
    this.number = 0,
  });

  final String id;
  final String title;
  final String imageUrl;

  /// Numéro de chaîne (Live uniquement).
  final int number;

  Map<String, Object> toJson() => {
        'id': id,
        'title': title,
        'image': imageUrl,
        'number': number,
      };

  static CatalogPreviewItem? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final title = raw['title'];
    if (id is! String || title is! String) return null;
    final image = raw['image'];
    final number = raw['number'];
    return CatalogPreviewItem(
      id: id,
      title: title,
      imageUrl: image is String ? image : '',
      number: number is int ? number : 0,
    );
  }
}

/// Aperçu disque des [maxItems] premiers posters de chaque section
/// (`live`, `vod`, `series`) et de chaque abonnement.
///
/// Il sert à afficher une grille instantanément pendant que le catalogue se
/// charge. Chaque enregistrement **remplace** le précédent : on écrit un
/// fichier temporaire puis on le renomme, de sorte qu'un aperçu n'est jamais
/// partiel et que les anciennes données disparaissent à chaque mise à jour.
/// Toute erreur vaut « pas d'aperçu ».
class CatalogPreviewCache {
  CatalogPreviewCache._();

  @visibleForTesting
  CatalogPreviewCache.forTesting(String directoryPath)
      : _dirPath = directoryPath;

  static final CatalogPreviewCache instance = CatalogPreviewCache._();

  static const int maxItems = 50;

  String? _dirPath;
  final Map<String, String> _lastSignatures = {};

  /// Écritures en cours par section : deux `replace` simultanés partageaient le
  /// même fichier `.tmp`, et le second échouait au renommage (« No such file »).
  final Map<String, Future<void>> _writeTails = {};

  Future<Directory> _dir() async {
    final known = _dirPath;
    if (known != null) return Directory(known);
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}/catalog_preview');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    _dirPath = dir.path;
    return dir;
  }

  static String _safe(String value) =>
      value.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');

  Future<File> _file(String kind, String subscriptionId) async =>
      File('${(await _dir()).path}/${_safe(kind)}_${_safe(subscriptionId)}.json');

  Future<List<CatalogPreviewItem>> read(
    String kind,
    String subscriptionId,
  ) async {
    final result = await safeAsync<List<CatalogPreviewItem>>(
      () async {
        final file = await _file(kind, subscriptionId);
        if (!file.existsSync()) return const <CatalogPreviewItem>[];
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is! List) return const <CatalogPreviewItem>[];
        return [
          for (final raw in decoded)
            if (CatalogPreviewItem.fromJson(raw) case final item?) item,
        ];
      },
      context: 'CatalogPreviewCache.read',
      fallbackValue: const <CatalogPreviewItem>[],
    );
    return result.valueOrNull ?? const <CatalogPreviewItem>[];
  }

  /// Remplace l'aperçu. Sans effet si les 50 premiers éléments n'ont pas changé.
  Future<void> replace(
    String kind,
    String subscriptionId,
    List<CatalogPreviewItem> items,
  ) async {
    if (items.isEmpty) return;
    final top = items.take(maxItems).toList(growable: false);
    final signature = top.map((e) => '${e.id}|${e.imageUrl}').join(',');
    final key = '$kind|$subscriptionId';
    if (_lastSignatures[key] == signature) return;
    final previous = _writeTails[key] ?? Future<void>.value();
    final write = previous.then((_) async {
      if (_lastSignatures[key] == signature) return;
      await safeAsync<void>(
        () async {
          final file = await _file(kind, subscriptionId);
          final temp = File('${file.path}.tmp');
          await temp.writeAsString(
            jsonEncode([for (final item in top) item.toJson()]),
            flush: true,
          );
          await temp.rename(file.path);
          _lastSignatures[key] = signature;
        },
        context: 'CatalogPreviewCache.replace',
        fallbackValue: null,
      );
    });
    _writeTails[key] = write;
    await write;
    if (identical(_writeTails[key], write)) _writeTails.remove(key);
  }

  /// Supprime tous les aperçus (purge du cache).
  Future<void> clear() async {
    _lastSignatures.clear();
    await safeAsync<void>(
      () async {
        final dir = await _dir();
        if (dir.existsSync()) {
          for (final entity in dir.listSync()) {
            if (entity is File) entity.deleteSync();
          }
        }
      },
      context: 'CatalogPreviewCache.clear',
      fallbackValue: null,
    );
  }
}
