import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:orbit_3d_flutter/core/utils/app_log.dart';
import 'package:orbit_3d_flutter/core/utils/logger_service.dart';
import 'package:orbit_3d_flutter/models/movie.dart';
import 'package:orbit_3d_flutter/models/movie_compact.dart';
import 'package:orbit_3d_flutter/models/series.dart';
import 'package:orbit_3d_flutter/models/series_compact.dart';
import 'package:orbit_3d_flutter/providers/content_filter_provider.dart';
import 'package:orbit_3d_flutter/services/catalog_item_codec.dart';
import 'package:orbit_3d_flutter/services/catalog_memory_index.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

part 'catalog_db_filters.dart';

/// Types de catalogue stockés.
enum CatalogKind { vod, series }

class _CatalogVisitorError {
  const _CatalogVisitorError(this.error, this.stackTrace);
  final Object error;
  final StackTrace stackTrace;
}

String _catalogSignature(({Uint8List bytes, int itemCount}) input) =>
    CatalogDb.signatureOf(input.bytes, input.itemCount);

/// Ordres de tri exécutés par SQLite.
enum CatalogSort {
  recentlyAdded,
  recentlyAddedAsc,
  title,
  titleDesc,
  rating,
  ratingAsc,
  year,
  yearAsc,
}

/// Catalogue Films / Séries dans SQLite (champs de navigation uniquement).
///
/// Les ~100 000 titres ne sont plus tous gardés en mémoire pour la navigation :
/// les écrans interrogent une page à la fois (catégorie, recherche, tri), sans
/// refiltrer toute la liste à chaque frappe. Le détail complet (description,
/// casting, URL) reste chargé à la demande.
///
/// Toute erreur (plateforme sans sqflite, disque plein, base corrompue) vaut
/// « base indisponible » : [isAvailable] devient faux et l'appelant retombe sur
/// le chemin en mémoire. Aucune exception ne remonte.
class CatalogDb {
  CatalogDb._()
      : afterBatchForTesting = null,
        maxDatabaseBytes = _defaultMaxDatabaseBytes,
        maxAbandonedGenerations = _defaultMaxAbandonedGenerations;

  static final CatalogDb instance = CatalogDb._();

  /// Constructeur de test : base et chemin injectés.
  @visibleForTesting
  CatalogDb.forTesting(
    this._testPath, {
    this.afterBatchForTesting,
    this.maxDatabaseBytes = _defaultMaxDatabaseBytes,
    this.maxAbandonedGenerations = _defaultMaxAbandonedGenerations,
  });

  static const String _dbName = 'orbit_catalog.db';
  static const int _schemaVersion = 10;
  static const String _createCategoryIndex =
      'CREATE INDEX idx_items_cat ON items(kind, sub_key, category_id)';
  static const String _createAddedIndex =
      'CREATE INDEX idx_items_added_full ON items('
      'kind, sub_key, sort_added DESC, title_key, id)';
  static const String _createCategoryAddedIndex =
      'CREATE INDEX idx_items_cat_added ON items('
      'kind, sub_key, category_id, sort_added DESC, title_key, id)';
  static const int _insertChunk = 500;

  /// Deux générations complètes (≈ 115 000 titres) pèsent ≈ 300 Mo ; au-delà de
  /// ce seuil, la base est gonflée par des générations abandonnées.
  static const int _defaultMaxDatabaseBytes = 800 * 1024 * 1024;

  /// Nombre de générations abandonnées (écritures interrompues) à partir
  /// duquel la base est recréée plutôt que nettoyée ligne à ligne.
  static const int _defaultMaxAbandonedGenerations = 3;
  static int _nextGeneration = 0;

  String? _testPath;
  final Future<void> Function()? afterBatchForTesting;
  final int maxDatabaseBytes;
  final int maxAbandonedGenerations;
  Future<void> _writeTail = Future<void>.value();
  Future<Database?>? _opening;
  bool _failed = false;

  bool get isAvailable => !_failed;

  @visibleForTesting
  Future<void> closeForTesting() async {
    final db = await _opening;
    await db?.close();
    _opening = null;
  }

  /// Incrémenté à chaque écriture réussie : les providers qui dépendent de la
  /// base se rafraîchissent quand un nouveau catalogue devient disponible.
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);

  /// Incrémenté à chaque lot écrit : une écriture de ~100 000 titres dure
  /// plusieurs minutes sur une TV d'entrée de gamme, les écrans de chargement
  /// s'en servent pour distinguer « long mais actif » de « bloqué ».
  static final ValueNotifier<int> writeProgress = ValueNotifier<int>(0);

  /// Empreinte du catalogue complet, différente de l'ancien format échantillonné.
  static String signatureOf(Uint8List bytes, int itemCount) {
    return 'sha256:${sha256.convert(bytes)}:$itemCount';
  }

  static Future<String> signatureInBackground(Uint8List bytes, int itemCount) =>
      compute(_catalogSignature, (bytes: bytes, itemCount: itemCount));

  /// Réécrit les films seulement si le contenu source a changé.
  Future<void> syncMovies(
    String subKey,
    String signature,
    List<Movie> movies,
  ) async {
    if (await isCurrent(CatalogKind.vod, subKey, signature)) return;
    await replaceMovies(subKey, signature, movies, skipIfCurrent: true);
  }

  /// Réécrit les séries seulement si le contenu source a changé.
  Future<void> syncSeries(
    String subKey,
    String signature,
    List<Series> series,
  ) async {
    if (await isCurrent(CatalogKind.series, subKey, signature)) return;
    await replaceSeries(subKey, signature, series, skipIfCurrent: true);
  }

  Future<Database?> _db() {
    return _opening ??= _open();
  }

  /// Ouvre (et migre au besoin) la base sans attendre la première requête.
  ///
  /// Après une mise à jour qui ajoute une migration, la première ouverture peut
  /// durer plusieurs dizaines de secondes sur une TV d'entrée de gamme
  /// (création d'index sur ≈ 100 000 lignes). La lancer pendant que
  /// l'utilisateur choisit son profil évite de la payer devant l'accueil. Sans
  /// effet si la base est déjà ouverte, en cours d'ouverture ou indisponible ;
  /// ne lève jamais.
  Future<void> warmUp() async {
    if (_failed) return;
    try {
      await _db();
    } catch (_) {
      // `_open` journalise déjà l'échec et marque la base indisponible.
    }
  }

  Future<int> _databaseBytes(String path) async {
    var total = 0;
    for (final suffix in const ['', '-wal', '-shm', '-journal']) {
      try {
        final file = File('$path$suffix');
        if (await file.exists()) total += await file.length();
      } catch (_) {
        // Fichier supprimé entre-temps.
      }
    }
    return total;
  }

  /// Taille des fichiers du dossier des bases : diagnostic d'un stockage saturé.
  Future<void> _logDatabaseFiles(String path) async {
    try {
      final directory = Directory(p.dirname(path));
      if (!await directory.exists()) return;
      final parts = <String>[];
      await for (final entity in directory.list(followLinks: false)) {
        if (entity is! File) continue;
        parts.add('${p.basename(entity.path)}=${await entity.length() ~/ 1024}Ko');
      }
      logDiag('STORAGE databases ${parts.join(' ')}');
    } catch (_) {
      // Journalisation de diagnostic : jamais bloquante.
    }
  }

  Future<Database?> _open() async {
    final openWatch = Stopwatch()..start();
    try {
      final path = _testPath ?? p.join(await getDatabasesPath(), _dbName);
      await _logDatabaseFiles(path);
      if (await _databaseBytes(path) > maxDatabaseBytes) {
        // Le catalogue n'est qu'un cache reconstructible : au-delà de ce seuil,
        // des générations abandonnées (synchronisations interrompues) l'ont
        // gonflé, et les supprimer ligne à ligne prendrait des heures.
        logDiag('CATALOG db reset reason=size');
        await deleteDatabase(path);
      }
      Future<Database> openAt() => openDatabase(
        path,
        version: _schemaVersion,
        onConfigure: (db) async {
          // Doit précéder toute création de table : sur une base neuve, les
          // pages libérées par un nettoyage peuvent être rendues au système
          // (sinon le fichier ne rétrécit jamais).
          await db.rawQuery('PRAGMA auto_vacuum = INCREMENTAL');
          await db.rawQuery('PRAGMA journal_mode = WAL');
          await db.execute('PRAGMA synchronous = NORMAL');
          await db.rawQuery('PRAGMA journal_size_limit = 67108864');
        },
        onCreate: (db, _) async {
          await db.execute('''
            CREATE TABLE items (
              kind INTEGER NOT NULL,
              sub_key TEXT NOT NULL,
              id TEXT NOT NULL,
              title TEXT NOT NULL,
              title_key TEXT NOT NULL,
              search_key TEXT NOT NULL,
              poster TEXT NOT NULL,
              year INTEGER NOT NULL,
              genre TEXT NOT NULL,
              rating REAL NOT NULL,
              category_id TEXT NOT NULL,
              pegi TEXT,
              added INTEGER NOT NULL,
              sort_added INTEGER NOT NULL,
              stream_id TEXT NOT NULL DEFAULT '',
              ext TEXT NOT NULL DEFAULT '',
              is_adult INTEGER NOT NULL DEFAULT -1,
              is_violent INTEGER NOT NULL DEFAULT -1,
              full_json TEXT NOT NULL DEFAULT '',
              source_order INTEGER NOT NULL DEFAULT -1,
              PRIMARY KEY (kind, sub_key, id)
            ) WITHOUT ROWID
          ''');
          await db.execute(_createCategoryIndex);
          await db.execute(_createAddedIndex);
          await db.execute(_createCategoryAddedIndex);
          await db.execute(
            'CREATE INDEX idx_items_title ON items(kind, sub_key, title_key)',
          );
          await db.execute(
            'CREATE INDEX idx_items_cat_title ON items(kind, sub_key, category_id, title_key, id)',
          );
          await db.execute(
            'CREATE INDEX idx_items_source_order ON items(kind, sub_key, source_order)',
          );
          await db.execute('''
            CREATE TABLE meta (
              kind INTEGER NOT NULL,
              sub_key TEXT NOT NULL,
              signature TEXT NOT NULL,
              count INTEGER NOT NULL,
              updated_at INTEGER NOT NULL,
              data_key TEXT,
              classification_version INTEGER NOT NULL DEFAULT 0,
              PRIMARY KEY (kind, sub_key)
            )
          ''');
          await db.execute('''
            CREATE TABLE pending_cleanup (
              kind INTEGER NOT NULL,
              data_key TEXT NOT NULL,
              PRIMARY KEY (kind, data_key)
            ) WITHOUT ROWID
          ''');
        },
        onUpgrade: (db, oldVersion, newVersion) async {
          if (oldVersion < 2) {
            await db.execute('ALTER TABLE meta ADD COLUMN data_key TEXT');
            await db.execute(
              'CREATE INDEX idx_items_title ON items(kind, sub_key, title_key)',
            );
            await db.execute('''
              CREATE TABLE pending_cleanup (
                kind INTEGER NOT NULL,
                data_key TEXT NOT NULL,
                PRIMARY KEY (kind, data_key)
              ) WITHOUT ROWID
            ''');
          }
          if (oldVersion < 3) {
            await db.execute(
              'CREATE INDEX idx_items_cat_title ON items(kind, sub_key, category_id, title_key, id)',
            );
          }
          if (oldVersion < 4) {
            await db.execute(
              'ALTER TABLE items ADD COLUMN sort_added INTEGER NOT NULL DEFAULT 0',
            );
            await db.execute('UPDATE items SET sort_added = added');
            await db.execute('DROP INDEX IF EXISTS idx_items_added');
            await db.execute(
              'CREATE INDEX idx_items_added ON items(kind, sub_key, sort_added DESC)',
            );
          }
          if (oldVersion < 5) {
            await db.execute(
              'ALTER TABLE items ADD COLUMN is_adult INTEGER NOT NULL DEFAULT -1',
            );
            await db.execute(
              'ALTER TABLE items ADD COLUMN is_violent INTEGER NOT NULL DEFAULT -1',
            );
            await db.execute(
              'ALTER TABLE meta ADD COLUMN classification_version INTEGER NOT NULL DEFAULT 0',
            );
          }
          if (oldVersion < 6) {
            await db.execute(
              "ALTER TABLE items ADD COLUMN full_json TEXT NOT NULL DEFAULT ''",
            );
          }
          if (oldVersion < 7) {
            await db.execute(
              'ALTER TABLE items ADD COLUMN source_order INTEGER NOT NULL DEFAULT -1',
            );
          }
          if (oldVersion < 8) {
            await db.execute(
              'CREATE INDEX idx_items_source_order ON items(kind, sub_key, source_order)',
            );
          }
          if (oldVersion < 9) {
            // Index couvrant tout le ORDER BY des pages : sans eux, la première
            // page de Films (tri « récemment ajoutés ») pouvait parcourir et
            // trier ≈ 100 000 lignes (≈ 0,2-0,7 s sur PC, bien plus sur TV).
            // `idx_items_added` en est un préfixe : il devient inutile.
            await db.execute(_createAddedIndex);
            await db.execute(_createCategoryAddedIndex);
            await db.execute('DROP INDEX IF EXISTS idx_items_added');
          }
          if (oldVersion < 10) {
            // Index étroit servant aux comptages par catégorie (GROUP BY) : le
            // retirer en v9 faisait passer ce comptage de quelques centaines de
            // ms à 5,1 s sur la TV (mesuré), devant la première page de Films.
            await db.execute(
              'CREATE INDEX IF NOT EXISTS idx_items_cat ON items(kind, sub_key, category_id)',
            );
          }
        },
      );
      var db = await openAt();
      final abandoned = Sqflite.firstIntValue(
            await db.rawQuery('SELECT COUNT(*) FROM pending_cleanup'),
          ) ??
          0;
      if (abandoned >= maxAbandonedGenerations) {
        logDiag('CATALOG db reset reason=abandoned generations=$abandoned');
        await db.close();
        await deleteDatabase(path);
        db = await openAt();
      }
      unawaited(_cleanupPending(db));
      logDiag('DBQ open ms=${openWatch.elapsedMilliseconds}');
      return db;
    } catch (e) {
      _failed = true;
      LoggerService.instance.error('CatalogDb indisponible : $e', tag: 'db');
      return null;
    }
  }

  /// Vrai si le catalogue stocké correspond déjà à [signature] (même contenu
  /// source) : inutile de le réécrire.
  Future<bool> isCurrent(
    CatalogKind kind,
    String subKey,
    String signature,
  ) async {
    final db = await _db();
    if (db == null) return false;
    try {
      final rows = await db.query(
        'meta',
        where: 'kind = ? AND sub_key = ?',
        whereArgs: [kind.index, subKey],
      );
      if (rows.isEmpty) return false;
      return rows.first['signature'] == signature &&
          _asInt(rows.first['count']) > 0 &&
          _asInt(rows.first['classification_version']) == 3;
    } catch (_) {
      return false;
    }
  }

  /// Confirme que chaque entrée de la source est présente dans une génération
  /// classifiée publiée ; les identifiants absents ou répétés réduisent count.
  Future<bool> matchesCompleteSource(
    CatalogKind kind,
    String subKey,
    Uint8List bytes,
  ) async {
    final db = await _db();
    if (db == null || bytes.isEmpty) return false;
    try {
      final rows = await db.query(
        'meta',
        columns: ['count'],
        where: 'kind = ? AND sub_key = ?',
        whereArgs: [kind.index, subKey],
      );
      if (rows.isEmpty) return false;
      final count = _asInt(rows.first['count']);
      if (count <= 0) return false;
      final signature = await signatureInBackground(bytes, count);
      return await isCurrent(kind, subKey, signature);
    } catch (error) {
      LoggerService.instance.error(
        'CatalogDb vérification de source : ${error.runtimeType}',
        tag: 'db',
      );
      return false;
    }
  }

  /// Vérifie une empreinte déjà calculée en flux contre la génération active.
  Future<bool> matchesCompleteDigest(
    CatalogKind kind,
    String subKey,
    String digest,
  ) async {
    final db = await _db();
    if (db == null || digest.isEmpty) return false;
    try {
      final rows = await db.query(
        'meta',
        columns: ['count'],
        where: 'kind = ? AND sub_key = ?',
        whereArgs: [kind.index, subKey],
      );
      if (rows.isEmpty) return false;
      final count = _asInt(rows.first['count']);
      if (count <= 0) return false;
      return await isCurrent(kind, subKey, 'sha256:$digest:$count');
    } catch (error) {
      LoggerService.instance.error(
        'CatalogDb vérification de source : ${error.runtimeType}',
        tag: 'db',
      );
      return false;
    }
  }

  /// Vrai si un catalogue non vide est stocké pour cet abonnement.
  Future<bool> hasData(CatalogKind kind, String subKey) async {
    final db = await _db();
    if (db == null) return false;
    try {
      final rows = await db.query(
        'meta',
        columns: ['count'],
        where: 'kind = ? AND sub_key = ?',
        whereArgs: [kind.index, subKey],
      );
      return rows.isNotEmpty && _asInt(rows.first['count']) > 0;
    } catch (_) {
      return false;
    }
  }

  /// Older generations lack classification and must not serve filtered views.
  Future<bool> hasClassifiedData(CatalogKind kind, String subKey) async {
    final db = await _db();
    if (db == null) return false;
    try {
      final rows = await db.query(
        'meta',
        columns: ['count', 'classification_version'],
        where: 'kind = ? AND sub_key = ?',
        whereArgs: [kind.index, subKey],
      );
      return rows.isNotEmpty &&
          _asInt(rows.first['count']) > 0 &&
          _asInt(rows.first['classification_version']) >= 2;
    } catch (error) {
      LoggerService.instance.error(
        'CatalogDb classification indisponible : $error',
        tag: 'db',
      );
      return false;
    }
  }

  Future<void> replaceMovies(
    String subKey,
    String signature,
    List<Movie> movies, {
    bool skipIfCurrent = false,
  }) {
    return _replace(
      CatalogKind.vod,
      subKey,
      signature,
      movies.length,
      skipIfCurrent: skipIfCurrent,
      (i) {
        final m = movies[i];
        const filter = ContentFilter.none();
        return _row(
          CatalogKind.vod,
          subKey,
          id: m.id,
          title: m.title,
          genre: m.genre,
          poster: m.posterUrl,
          year: m.year,
          rating: m.rating,
          categoryId: m.categoryId,
          pegi: m.pegi,
          added: m.addedDate,
          streamId: m.streamId,
          ext: m.containerExtension,
          isAdult: filter.isAdultMovie(m),
          isViolent: filter.isViolentMovie(m),
          fullJson: encodeCatalogMovie(m),
          sourceOrder: i,
        );
      },
    );
  }

  Future<void> replaceSeries(
    String subKey,
    String signature,
    List<Series> series, {
    bool skipIfCurrent = false,
  }) {
    return _replace(
      CatalogKind.series,
      subKey,
      signature,
      series.length,
      skipIfCurrent: skipIfCurrent,
      (i) {
        final s = series[i];
        const filter = ContentFilter.none();
        return _row(
          CatalogKind.series,
          subKey,
          id: s.id,
          title: s.title,
          genre: s.genre,
          poster: s.coverUrl,
          year: s.year,
          rating: s.rating,
          categoryId: s.categoryId,
          pegi: s.pegi,
          added: s.addedDate,
          sortAdded: s.catalogSortDate,
          isAdult: filter.isAdultSeries(s),
          isViolent: filter.isViolentSeries(s),
          fullJson: encodeCatalogSeries(s),
          sourceOrder: i,
        );
      },
    );
  }

  Map<String, Object?> _row(
    CatalogKind kind,
    String subKey, {
    required String id,
    required String title,
    required String genre,
    required String poster,
    required int year,
    required double rating,
    required String categoryId,
    required String? pegi,
    required DateTime? added,
    DateTime? sortAdded,
    String streamId = '',
    String ext = '',
    required bool isAdult,
    required bool isViolent,
    required String fullJson,
    required int sourceOrder,
  }) {
    final lowerTitle = title.toLowerCase();
    return {
      'kind': kind.index,
      'sub_key': subKey,
      'id': id,
      'title': title,
      'title_key': lowerTitle,
      'search_key': '$lowerTitle\u0001${genre.toLowerCase()}',
      'poster': poster,
      'stream_id': streamId,
      'ext': ext,
      'year': year,
      'genre': genre,
      'rating': rating,
      'category_id': categoryId,
      'pegi': pegi,
      'added': added == null ? 0 : added.millisecondsSinceEpoch ~/ 1000,
      'sort_added': ((sortAdded ?? added)?.millisecondsSinceEpoch ?? 0) ~/ 1000,
      'is_adult': isAdult ? 1 : 0,
      'is_violent': isViolent ? 1 : 0,
      'full_json': fullJson,
      'source_order': sourceOrder,
    };
  }

  Future<void> _replace(
    CatalogKind kind,
    String subKey,
    String signature,
    int total,
    Map<String, Object?> Function(int index) rowAt, {
    bool skipIfCurrent = false,
  }) async {
    final previousWrite = _writeTail;
    final finished = Completer<void>();
    _writeTail = finished.future;
    await previousWrite;
    final db = await _db();
    if (db == null) {
      finished.complete();
      return;
    }
    // Une synchronisation identique peut déjà être passée pendant l'attente
    // (deux mises à jour qui se chevauchent) : la réécrire doublerait des
    // minutes d'écriture et de nettoyage sur une TV d'entrée de gamme.
    if (skipIfCurrent && await isCurrent(kind, subKey, signature)) {
      finished.complete();
      return;
    }
    final stageKey =
        'orbit-stage:${DateTime.now().microsecondsSinceEpoch}:${_nextGeneration++}';
    var published = false;
    try {
      await db.insert('pending_cleanup', {
        'kind': kind.index,
        'data_key': stageKey,
      });
      var i = 0;
      var chunks = 0;
      final writeWatch = Stopwatch()..start();
      while (i < total) {
        await db.transaction((txn) async {
          final end = (i + _insertChunk).clamp(0, total);
          final batch = txn.batch();
          for (; i < end; i++) {
            final row = rowAt(i);
            if ((row['id'] as String).isEmpty) continue;
            row['sub_key'] = stageKey;
            batch.insert(
              'items',
              row,
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
          }
          await batch.commit(noResult: true);
        });
        await afterBatchForTesting?.call();
        writeProgress.value++;
        if (++chunks % 40 == 0) {
          logDiag('CATALOG kind=${kind.name} step=database_rows '
              'rows=$i/$total elapsedMs=${writeWatch.elapsedMilliseconds}');
        }
        await Future<void>.delayed(Duration.zero);
      }
      String? oldKey;
      await db.transaction((txn) async {
        final old = await txn.query(
          'meta',
          columns: ['data_key'],
          where: 'kind = ? AND sub_key = ?',
          whereArgs: [kind.index, subKey],
        );
        if (old.isNotEmpty) {
          oldKey = old.first['data_key'] as String? ?? subKey;
          await txn.insert(
            'pending_cleanup',
            {'kind': kind.index, 'data_key': oldKey},
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        final stored = Sqflite.firstIntValue(
              await txn.rawQuery(
                'SELECT COUNT(*) FROM items WHERE kind = ? AND sub_key = ?',
                [kind.index, stageKey],
              ),
            ) ??
            0;
        await txn.insert(
          'meta',
          {
            'kind': kind.index,
            'sub_key': subKey,
            'signature': signature,
            'count': stored,
            'updated_at': DateTime.now().millisecondsSinceEpoch,
            'data_key': stageKey,
            'classification_version': 3,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        await txn.delete(
          'pending_cleanup',
          where: 'kind = ? AND data_key = ?',
          whereArgs: [kind.index, stageKey],
        );
      });
      published = true;
      revision.value++;
      if (oldKey != null && oldKey != stageKey) {
        await _deleteRowsInBatches(db, kind, oldKey!);
        await db.delete(
          'pending_cleanup',
          where: 'kind = ? AND data_key = ?',
          whereArgs: [kind.index, oldKey],
        );
      }
      await _truncateWal(db);
    } catch (e) {
      _failed = true;
      LoggerService.instance.error('CatalogDb écriture : $e', tag: 'db');
      if (!published) {
        try {
          await _deleteRowsInBatches(db, kind, stageKey);
          await db.delete(
            'pending_cleanup',
            where: 'kind = ? AND data_key = ?',
            whereArgs: [kind.index, stageKey],
          );
        } catch (cleanupError) {
          LoggerService.instance.error(
            'CatalogDb nettoyage : $cleanupError',
            tag: 'db',
          );
        }
      }
    } finally {
      finished.complete();
    }
  }

  Future<void> _cleanupPending(Database db) async {
    final previousWrite = _writeTail;
    final finished = Completer<void>();
    _writeTail = finished.future;
    await previousWrite;
    try {
      final pending = await db.query('pending_cleanup');
      if (pending.isNotEmpty) {
        logDiag('DBQ cleanup start entries=${pending.length}');
      }
      for (final entry in pending) {
        final kind = CatalogKind.values[_asInt(entry['kind'])];
        final key = entry['data_key'] as String;
        await _deleteRowsInBatches(db, kind, key);
        await db.delete(
          'pending_cleanup',
          where: 'kind = ? AND data_key = ?',
          whereArgs: [kind.index, key],
        );
      }
    } catch (error) {
      LoggerService.instance.error(
        'CatalogDb nettoyage différé : $error',
        tag: 'db',
      );
    } finally {
      finished.complete();
    }
  }

  /// Taille d'un lot de suppression. Chaque ligne retirée met à jour les index
  /// de la table : un lot de 500 lignes occupait l'unique thread SQLite — que
  /// partagent les pages du catalogue et le cache d'images — assez longtemps
  /// pour que de simples requêtes attendent des secondes (cache d'images : 47 s
  /// pour les 10 premières jaquettes, mesuré pendant un nettoyage sur la TV).
  static const int _cleanupChunk = 100;

  Future<void> _deleteRowsInBatches(
    Database db,
    CatalogKind kind,
    String key,
  ) async {
    final watch = Stopwatch()..start();
    var total = 0;
    var slowestMs = 0;
    int deleted;
    do {
      final batch = Stopwatch()..start();
      deleted = await db.rawDelete(
        'DELETE FROM items WHERE kind = ? AND sub_key = ? AND id IN '
        '(SELECT id FROM items WHERE kind = ? AND sub_key = ? LIMIT ?)',
        [kind.index, key, kind.index, key, _cleanupChunk],
      );
      total += deleted;
      slowestMs = math.max(slowestMs, batch.elapsedMilliseconds);
      // Pause proportionnelle au lot : le thread reste libre les deux tiers du
      // temps pour les lectures de l'utilisateur.
      await Future<void>.delayed(Duration(microseconds: batch.elapsedMicroseconds * 2));
    } while (deleted == _cleanupChunk);
    if (total > 0) {
      logDiag('DBQ cleanup rows=$total ms=${watch.elapsedMilliseconds} '
          'slowestBatchMs=$slowestMs');
    }
    await _reclaimFreePages(db);
  }

  /// Rend au système les pages libérées par un nettoyage, par tranches de 4 Mo
  /// (une base en auto-vacuum incrémental uniquement : sur une ancienne base,
  /// l'opération est sans effet et ne boucle pas).
  Future<void> _reclaimFreePages(Database db) async {
    try {
      final mode = Sqflite.firstIntValue(
        await db.rawQuery('PRAGMA auto_vacuum'),
      );
      if (mode != 2) return;
      var free = Sqflite.firstIntValue(
            await db.rawQuery('PRAGMA freelist_count'),
          ) ??
          0;
      while (free > 0) {
        final step = Stopwatch()..start();
        await db.rawQuery('PRAGMA incremental_vacuum(1024)');
        final remaining = Sqflite.firstIntValue(
              await db.rawQuery('PRAGMA freelist_count'),
            ) ??
            0;
        if (remaining >= free) break;
        free = remaining;
        await Future<void>.delayed(Duration(microseconds: step.elapsedMicroseconds * 2));
      }
    } catch (error) {
      LoggerService.instance.error(
        'CatalogDb compactage : ${error.runtimeType}',
        tag: 'db',
      );
    }
  }

  /// Ramène le journal d'écriture (WAL) à zéro : sans cela il peut grossir de
  /// plusieurs centaines de Mo pendant une longue synchronisation.
  Future<void> _truncateWal(Database db) async {
    try {
      await db.rawQuery('PRAGMA wal_checkpoint(TRUNCATE)');
    } catch (error) {
      LoggerService.instance.error(
        'CatalogDb journal : ${error.runtimeType}',
        tag: 'db',
      );
    }
  }

  /// Taille occupée sur le disque (base, journal et fichiers annexes).
  Future<int> sizeOnDisk() async {
    final path = _testPath ?? p.join(await getDatabasesPath(), _dbName);
    return _databaseBytes(path);
  }

  /// Supprime tout le catalogue local (fichier compris). Sans danger : il se
  /// reconstruit à la prochaine mise à jour ; en attendant, les écrans
  /// retombent sur le chargement en mémoire.
  Future<void> reset() async {
    final previousWrite = _writeTail;
    final finished = Completer<void>();
    _writeTail = finished.future;
    try {
      await previousWrite;
      final path = _testPath ?? p.join(await getDatabasesPath(), _dbName);
      final opening = _opening;
      _opening = null;
      try {
        final db = await opening;
        await db?.close();
      } catch (_) {
        // Base déjà inutilisable : on supprime simplement le fichier.
      }
      await deleteDatabase(path);
      _failed = false;
      revision.value++;
    } finally {
      finished.complete();
    }
  }

  /// Supprime le catalogue d'un abonnement (ou tout si [subKey] est nul).
  Future<void> clear({CatalogKind? kind, String? subKey}) async {
    final previousWrite = _writeTail;
    final finished = Completer<void>();
    _writeTail = finished.future;
    await previousWrite;
    final db = await _db();
    if (db == null) {
      finished.complete();
      return;
    }
    try {
      final where = <String>[];
      final args = <Object>[];
      if (kind != null) {
        where.add('kind = ?');
        args.add(kind.index);
      }
      if (subKey != null) {
        where.add('sub_key = ?');
        args.add(subKey);
      }
      final clause = where.isEmpty ? null : where.join(' AND ');
      final metadata = await db.transaction((txn) async {
        final rows = await txn.query(
          'meta',
          columns: ['kind', 'sub_key', 'data_key'],
          where: clause,
          whereArgs: args,
        );
        for (final entry in rows) {
          await txn.insert(
            'pending_cleanup',
            {
              'kind': entry['kind'],
              'data_key': entry['data_key'] ?? entry['sub_key'],
            },
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        await txn.delete('meta', where: clause, whereArgs: args);
        return rows;
      });
      if (metadata.isNotEmpty) revision.value++;
      for (final entry in metadata) {
        final key = entry['data_key'] as String? ?? entry['sub_key'] as String;
        await _deleteRowsInBatches(
          db,
          CatalogKind.values[_asInt(entry['kind'])],
          key,
        );
        await db.delete(
          'pending_cleanup',
          where: 'kind = ? AND data_key = ?',
          whereArgs: [entry['kind'], key],
        );
      }
    } catch (error) {
      LoggerService.instance.error('CatalogDb suppression : $error', tag: 'db');
    } finally {
      finished.complete();
    }
  }

  /// Génération courante du catalogue d'un abonnement : change à chaque
  /// réécriture, donc sert de version aux résultats de comptage mémorisés.
  Future<String?> _generationKey(
    Database db,
    CatalogKind kind,
    String subKey,
  ) async {
    try {
      final rows = await db.rawQuery(
        'SELECT COALESCE(data_key, sub_key) AS k FROM meta '
        'WHERE kind = ? AND sub_key = ?',
        [kind.index, subKey],
      );
      return rows.isEmpty ? null : rows.first['k'] as String?;
    } catch (_) {
      return null;
    }
  }

  /// Clé de mémorisation d'un comptage : génération du catalogue + filtre.
  String _countCacheKey(
    String type,
    CatalogKind kind,
    String generation,
    CatalogFilter f,
  ) {
    List<String> sorted(Iterable<String>? values) =>
        (values?.toList() ?? <String>[])..sort();
    final digest = sha1.convert(
      utf8.encode(
        [
          _testPath ?? '',
          f.categoryId,
          sorted(f.hiddenCategories).join(','),
          f.onlyIds == null ? '-' : sorted(f.onlyIds).join(','),
          f.query,
          sorted(f.hiddenContentIds).join(','),
          f.hideAdultContent,
          f.hideViolentContent,
        ].join('\u0001'),
      ),
    );
    return '$type|${kind.index}|$generation|$digest';
  }

  static const String _countCachePrefix = 'catalog_counts:';
  static const int _countCacheEntries = 12;

  Future<String?> _readCountCache(String key) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString('$_countCachePrefix$key');
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeCountCache(String key, String value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      const indexKey = '${_countCachePrefix}index';
      final index = prefs.getStringList(indexKey) ?? <String>[];
      index
        ..remove(key)
        ..add(key);
      while (index.length > _countCacheEntries) {
        await prefs.remove('$_countCachePrefix${index.removeAt(0)}');
      }
      await prefs.setString('$_countCachePrefix$key', value);
      await prefs.setStringList(indexKey, index);
    } catch (_) {
      // Mémorisation facultative : le prochain appel recalculera.
    }
  }

  /// Nombre d'éléments correspondant au filtre.
  ///
  /// Mémorisé par génération du catalogue et par filtre : le comptage parcourt
  /// le catalogue (jusqu'à 5 s sur la TV) sur l'unique thread SQLite natif,
  /// dont dépend aussi le cache d'images — les jaquettes attendaient sa fin.
  Future<int> count(
    CatalogKind kind,
    String subKey, {
    CatalogFilter filter = const CatalogFilter(),
  }) async {
    final db = await _db();
    if (db == null) return 0;
    try {
      final generation = await _generationKey(db, kind, subKey);
      final cacheKey = generation == null
          ? null
          : _countCacheKey('count', kind, generation, filter);
      if (cacheKey != null) {
        final cached = int.tryParse(await _readCountCache(cacheKey) ?? '');
        if (cached != null) return cached;
      }
      final q = _where(kind, subKey, filter);
      final result = Sqflite.firstIntValue(
            await _timed(
              'count:${kind.name}:ids=${filter.onlyIds?.length}',
              () => db.rawQuery(
                'SELECT COUNT(*) FROM items WHERE ${q.clause}',
                q.args,
              ),
            ),
          ) ??
          0;
      if (cacheKey != null) unawaited(_writeCountCache(cacheKey, '$result'));
      return result;
    } catch (_) {
      return 0;
    }
  }

  /// Vrai si au moins un élément porte une date d'ajout exploitable (sinon la
  /// catégorie « Nouveautés » se rabat sur l'année de sortie).
  Future<bool> hasAddedDates(CatalogKind kind, String subKey) async {
    final db = await _db();
    if (db == null) return false;
    try {
      final q = _where(kind, subKey, const CatalogFilter());
      final rows = await _timed(
        'hasAddedDates:${kind.name}',
        () => db.rawQuery(
          'SELECT 1 FROM items WHERE ${q.clause} AND sort_added > 0 LIMIT 1',
          q.args,
        ),
      );
      return rows.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// Effectifs par catégorie (hors catégories masquées), mémorisés par
  /// génération du catalogue et par filtre (voir [count]).
  Future<Map<String, int>> categoryCounts(
    CatalogKind kind,
    String subKey, {
    Set<String> hiddenCategories = const {},
    CatalogFilter? filter,
  }) async {
    final db = await _db();
    if (db == null) return const {};
    try {
      final active = filter ?? CatalogFilter(hiddenCategories: hiddenCategories);
      final generation = await _generationKey(db, kind, subKey);
      final cacheKey = generation == null
          ? null
          : _countCacheKey('categories', kind, generation, active);
      if (cacheKey != null) {
        final cached = await _readCountCache(cacheKey);
        if (cached != null) {
          try {
            final decoded = jsonDecode(cached) as Map<String, dynamic>;
            return {
              for (final e in decoded.entries) e.key: (e.value as num).toInt(),
            };
          } catch (_) {
            // Entrée illisible : on recalcule.
          }
        }
      }
      // Les catégories masquées sont retirées ensuite, en Dart : un NOT IN de
      // ~100 identifiants ajouté au GROUP BY coûtait 5,1 s sur la TV (107
      // catégories masquées mesurées), et empêche de se contenter d'un index.
      final hidden = active.hiddenCategories;
      final q = _where(
        kind,
        subKey,
        CatalogFilter(
          categoryId: active.categoryId,
          onlyIds: active.onlyIds,
          query: active.query,
          hiddenContentIds: active.hiddenContentIds,
          hideAdultContent: active.hideAdultContent,
          hideViolentContent: active.hideViolentContent,
        ),
      );
      final sql = 'SELECT category_id, COUNT(*) AS c FROM items WHERE ${q.clause} '
          'GROUP BY category_id';
      unawaited(_explainOnce(db, 'categoryCounts:${kind.name}', sql, q.args));
      final rows = await _timed(
        'categoryCounts:${kind.name}:hid=${hidden.length}',
        () => db.rawQuery(sql, q.args),
      );
      final result = {
        for (final r in rows)
          if ((r['category_id'] as String).isNotEmpty &&
              !hidden.contains(r['category_id']))
            r['category_id'] as String: _asInt(r['c']),
      };
      if (cacheKey != null) {
        unawaited(_writeCountCache(cacheKey, jsonEncode(result)));
      }
      return result;
    } catch (error) {
      LoggerService.instance.error(
        'CatalogDb : comptage par catégorie impossible ($error)',
        tag: 'db',
      );
      return const {};
    }
  }

  Future<List<Movie>> queryMovies(
    String subKey, {
    CatalogFilter filter = const CatalogFilter(),
    CatalogSort sort = CatalogSort.recentlyAdded,
    int limit = 120,
    int offset = 0,
    CatalogCursor? after,
  }) async {
    final rows = await _page(
      CatalogKind.vod,
      subKey,
      filter,
      sort,
      limit,
      offset,
      after,
    );
    return [for (final row in rows) _movieFromRow(row)];
  }

  static Movie _movieFromRow(Map<String, Object?> r) => Movie(
        id: r['id'] as String,
        title: r['title'] as String,
        description: '',
        posterUrl: r['poster'] as String,
        year: _asInt(r['year']),
        genre: r['genre'] as String,
        director: '',
        rating: (r['rating'] as num).toDouble(),
        pegi: (r['pegi'] as String?) ?? '',
        streamId: r['stream_id'] as String,
        containerExtension: r['ext'] as String,
        categoryId: r['category_id'] as String,
        addedDate: _date(r['added']),
        isCatalogSummary: true,
      );

  Future<List<MovieCompact>?> compactMovies(
    String subKey, {
    required CatalogFilter filter,
    bool Function()? stillValid,
  }) =>
      _compactItems(
        CatalogKind.vod,
        subKey,
        filter,
        (r) => MovieCompact.fromMovie(_movieFromRow(r)),
        stillValid,
      );

  Future<List<SeriesCompact>?> compactSeries(
    String subKey, {
    required CatalogFilter filter,
    bool Function()? stillValid,
  }) =>
      _compactItems(
        CatalogKind.series,
        subKey,
        filter,
        (r) => SeriesCompact(
          id: r['id'] as String,
          title: r['title'] as String,
          coverUrl: r['poster'] as String,
          year: _asInt(r['year']),
          genre: r['genre'] as String,
          rating: (r['rating'] as num).toDouble(),
          categoryId: r['category_id'] as String,
          pegi: r['pegi'] as String?,
          addedDate: _date(r['added']),
        ),
        stillValid,
      );

  /// Parcourt une génération complète sans conserver le catalogue en mémoire.
  /// Les résultats produits par [onBatch] doivent être abandonnés si la
  /// génération change ou si la lecture retourne false.
  Future<bool> visitMovies(
    String subKey, {
    required CatalogFilter filter,
    required Future<void> Function(List<Movie>) onBatch,
    bool Function()? stillValid,
    int batchSize = 500,
  }) =>
      _visitFullItems(
        CatalogKind.vod,
        subKey,
        filter,
        decodeCatalogMovie,
        onBatch,
        stillValid,
        batchSize,
      );

  Future<bool> visitSeries(
    String subKey, {
    required CatalogFilter filter,
    required Future<void> Function(List<Series>) onBatch,
    bool Function()? stillValid,
    int batchSize = 500,
  }) =>
      _visitFullItems(
        CatalogKind.series,
        subKey,
        filter,
        decodeCatalogSeries,
        onBatch,
        stillValid,
        batchSize,
      );

  Future<bool> _visitFullItems<T>(
    CatalogKind kind,
    String subKey,
    CatalogFilter filter,
    T Function(String) decode,
    Future<void> Function(List<T>) onBatch,
    bool Function()? stillValid,
    int batchSize,
  ) async {
    if (batchSize <= 0) {
      throw ArgumentError.value(batchSize, 'batchSize', 'must be positive');
    }
    final db = await _db();
    if (db == null) return false;
    try {
      Future<List<Map<String, Object?>>> generation() => db.query(
            'meta',
            columns: ['signature', 'count', 'classification_version', 'data_key'],
            where: 'kind = ? AND sub_key = ?',
            whereArgs: [kind.index, subKey],
          );
      final meta = await generation();
      if (meta.isEmpty) return false;
      final entry = meta.first;
      final signature = entry['signature'] as String;
      final count = _asInt(entry['count']);
      if (_asInt(entry['classification_version']) < 3 ||
          !signature.startsWith('sha256:') ||
          count <= 0 ||
          int.tryParse(signature.split(':').last) != count) {
        return false;
      }

      final q = _where(kind, subKey, filter);
      var lastOrder = -1;
      while (true) {
        if (stillValid?.call() == false) return false;
        final rows = await db.rawQuery(
          'SELECT full_json, source_order FROM items '
          'WHERE ${q.clause} AND source_order > ? '
          'ORDER BY source_order LIMIT ?',
          [...q.args, lastOrder, batchSize],
        );
        if (rows.isNotEmpty) {
          final batch = <T>[];
          for (final row in rows) {
            final json = row['full_json'] as String?;
            if (json == null || json.isEmpty) return false;
            batch.add(decode(json));
          }
          try {
            await onBatch(batch);
          } catch (error, stack) {
            throw _CatalogVisitorError(error, stack);
          }
        }
        if (rows.length < batchSize) break;
        lastOrder = _asInt(rows.last['source_order']);
        await Future<void>.delayed(Duration.zero);
      }
      final current = await generation();
      return stillValid?.call() != false &&
          current.isNotEmpty &&
          current.first['signature'] == entry['signature'] &&
          current.first['data_key'] == entry['data_key'] &&
          current.first['count'] == entry['count'] &&
          current.first['classification_version'] ==
              entry['classification_version'];
    } on _CatalogVisitorError catch (error) {
      Error.throwWithStackTrace(error.error, error.stackTrace);
    } catch (error, stack) {
      LoggerService.instance.error(
        'CatalogDb lecture complète impossible : ${error.runtimeType}',
        tag: 'db',
        error: error,
      );
      LoggerService.instance.error('$stack', tag: 'db');
      return false;
    }
  }

  /// Lot de la lecture compacte, dans l'ordre de la clé primaire. Le `+` devant
  /// `source_order` interdit à SQLite d'utiliser l'index sur cette colonne, qui
  /// réintroduirait les accès aléatoires (et un tri temporaire).
  static String _compactSql(String clause) =>
      'SELECT id, title, poster, stream_id, ext, year, genre, rating, '
      'category_id, pegi, added, source_order FROM items '
      'WHERE $clause AND +source_order > ? AND id > ? '
      'ORDER BY id LIMIT ?';

  /// Plan SQLite d'un lot de la lecture compacte : doit parcourir la clé
  /// primaire, sans index secondaire ni tri temporaire.
  @visibleForTesting
  Future<List<String>> explainCompact(
    CatalogKind kind,
    String subKey, {
    CatalogFilter filter = const CatalogFilter(),
  }) async {
    final db = await _db();
    if (db == null) return const [];
    final q = _where(kind, subKey, filter);
    final rows = await db.rawQuery(
      'EXPLAIN QUERY PLAN ${_compactSql(q.clause)}',
      [...q.args, -1, '', 1000],
    );
    return [for (final r in rows) r['detail'] as String];
  }

  Future<List<T>?> _compactItems<T>(
    CatalogKind kind,
    String subKey,
    CatalogFilter filter,
    T Function(Map<String, Object?>) convert,
    bool Function()? stillValid,
  ) async {
    final db = await _db();
    if (db == null) return null;
    try {
      Future<List<Map<String, Object?>>> generation() => db.query(
            'meta',
            columns: [
              'signature',
              'count',
              'classification_version',
              'data_key',
            ],
            where: 'kind = ? AND sub_key = ?',
            whereArgs: [kind.index, subKey],
          );
      final meta = await generation();
      if (meta.isEmpty || _asInt(meta.first['classification_version']) < 3) {
        return null;
      }
      final entry = meta.first;
      final signature = entry['signature'] as String;
      final count = _asInt(entry['count']);
      if (!signature.startsWith('sha256:') ||
          count <= 0 ||
          int.tryParse(signature.split(':').last) != count) {
        return null;
      }
      final q = _where(kind, subKey, filter);
      // Lecture dans l'ordre de la clé primaire (séquentielle sur le disque),
      // puis tri en mémoire sur l'ordre source. Paginer par `source_order`
      // coûtait un accès aléatoire par ligne dans une table de ~220 Mo : sur la
      // TV, 3 s par lot de 1 000 lignes, soit plus de cinq minutes pour
      // 100 000 films.
      final collected = <(int, T)>[];
      var lastId = '';
      const batchSize = 1000;
      final totalWatch = Stopwatch()..start();
      var batches = 0;
      while (true) {
        if (stillValid?.call() == false) return null;
        final rows = await _timed(
          'compact:${kind.name}:batch',
          () => db.rawQuery(
            _compactSql(q.clause),
            [...q.args, -1, lastId, batchSize],
          ),
        );
        batches++;
        for (final row in rows) {
          collected.add((_asInt(row['source_order']), convert(row)));
        }
        if (rows.length < batchSize) break;
        lastId = rows.last['id'] as String;
        await Future<void>.delayed(Duration.zero);
      }
      collected.sort((a, b) => a.$1.compareTo(b.$1));
      final result = [for (final item in collected) item.$2];
      logDiag(
        'DBQ compact:${kind.name} total ms=${totalWatch.elapsedMilliseconds} '
        'rows=${result.length} batches=$batches',
      );
      final current = await generation();
      if (stillValid?.call() == false ||
          current.isEmpty ||
          current.first['signature'] != entry['signature'] ||
          current.first['data_key'] != entry['data_key'] ||
          current.first['count'] != entry['count'] ||
          current.first['classification_version'] !=
              entry['classification_version']) {
        return null;
      }
      return result;
    } catch (error) {
      LoggerService.instance.error(
        'CatalogDb lecture compacte impossible : ${error.runtimeType}',
        tag: 'db',
      );
      return null;
    }
  }

  /// Retourne null si l'ordre source ou le catalogue complet ne sont pas
  /// disponibles : l'appelant doit alors conserver le chemin mémoire.
  Future<List<Movie>?> moviesNeedingEnrichment(
    String subKey, {
    required CatalogFilter filter,
    int limit = 30,
  }) async {
    final db = await _db();
    if (db == null) return null;
    try {
      final meta = await db.query(
        'meta',
        columns: ['signature', 'count', 'classification_version'],
        where: 'kind = ? AND sub_key = ?',
        whereArgs: [CatalogKind.vod.index, subKey],
      );
      if (meta.isEmpty || _asInt(meta.first['classification_version']) < 3) {
        return null;
      }
      final signature = meta.first['signature'] as String;
      final count = _asInt(meta.first['count']);
      if (!signature.startsWith('sha256:') ||
          count <= 0 ||
          int.tryParse(signature.split(':').last) != count) {
        return null;
      }
      final q = _where(CatalogKind.vod, subKey, filter);
      final rows = await db.rawQuery(
        'SELECT id, title, poster, stream_id, ext, year, genre, rating, '
        'category_id, pegi, added FROM items WHERE ${q.clause} '
        "AND (poster = '' OR rating <= 0) ORDER BY source_order LIMIT ?",
        [...q.args, limit],
      );
      return [for (final row in rows) _movieFromRow(row)];
    } catch (error) {
      LoggerService.instance.error(
        'CatalogDb sélection enrichissement : ${error.runtimeType}',
        tag: 'db',
      );
      return null;
    }
  }

  Future<String?> _fullJson(CatalogKind kind, String subKey, String id) async {
    final db = await _db();
    if (db == null) return null;
    try {
      final rows = await db.rawQuery(
        'SELECT full_json FROM items WHERE kind = ? AND id = ? AND sub_key = '
        '(SELECT COALESCE(data_key, sub_key) FROM meta WHERE kind = ? AND sub_key = ?)',
        [kind.index, id, kind.index, subKey],
      );
      final value = rows.isEmpty ? null : rows.first['full_json'] as String?;
      return value == null || value.isEmpty ? null : value;
    } catch (error) {
      LoggerService.instance.error(
        'CatalogDb lecture fiche impossible : $error',
        tag: 'db',
      );
      return null;
    }
  }

  Future<Movie?> fullMovie(String subKey, String id) async {
    final value = await _fullJson(CatalogKind.vod, subKey, id);
    if (value == null) return null;
    try {
      return decodeCatalogMovie(value);
    } catch (error) {
      LoggerService.instance
          .error('CatalogDb fiche film invalide : $error', tag: 'db');
      return null;
    }
  }

  Future<Series?> fullSeries(String subKey, String id) async {
    final value = await _fullJson(CatalogKind.series, subKey, id);
    if (value == null) return null;
    try {
      return decodeCatalogSeries(value);
    } catch (error) {
      LoggerService.instance
          .error('CatalogDb fiche série invalide : $error', tag: 'db');
      return null;
    }
  }

  Future<List<Series>> querySeries(
    String subKey, {
    CatalogFilter filter = const CatalogFilter(),
    CatalogSort sort = CatalogSort.recentlyAdded,
    int limit = 120,
    int offset = 0,
    CatalogCursor? after,
  }) async {
    final rows = await _page(
      CatalogKind.series,
      subKey,
      filter,
      sort,
      limit,
      offset,
      after,
    );
    return [
      for (final r in rows)
        Series(
          id: r['id'] as String,
          title: r['title'] as String,
          description: '',
          coverUrl: r['poster'] as String,
          year: _asInt(r['year']),
          genre: r['genre'] as String,
          director: '',
          rating: (r['rating'] as num).toDouble(),
          pegi: (r['pegi'] as String?) ?? '',
          episodes: const [],
          categoryId: r['category_id'] as String,
          addedDate: _date(r['added']),
          lastModifiedDate:
              _date(r['added']) == null ? _date(r['sort_added']) : null,
        ),
    ];
  }

  /// Opérations en cours sur l'unique connexion SQLite : une requête lente
  /// retarde toutes les suivantes, la file d'attente est invisible sans cela.
  int _opSeq = 0;
  final Map<int, String> _running = <int, String>{};
  final Set<String> _explained = <String>{};

  /// Journalise une fois par clé le plan SQLite réel de la requête (version
  /// de SQLite et statistiques de l'appareil, pas celles d'un poste de test).
  Future<void> _explainOnce(
    Database db,
    String key,
    String sql,
    List<Object?> args,
  ) async {
    if (!_explained.add(key)) return;
    try {
      final rows = await db.rawQuery('EXPLAIN QUERY PLAN $sql', args);
      logDiag(
        'DBQ plan $key: ${rows.map((r) => r['detail']).join(' | ')}',
      );
    } catch (_) {
      // Diagnostic seulement.
    }
  }

  /// Journalise (>= 150 ms) la durée d'une opération et celles déjà en cours
  /// quand elle a été émise : mesure l'attente en file, pas seulement la requête.
  Future<T> _timed<T>(String name, Future<T> Function() run) async {
    final id = ++_opSeq;
    final ahead = _running.values.join(',');
    final watch = Stopwatch()..start();
    _running[id] = name;
    try {
      return await run();
    } finally {
      _running.remove(id);
      if (watch.elapsedMilliseconds >= 150) {
        logDiag('DBQ $name ms=${watch.elapsedMilliseconds} ahead=[$ahead]');
      }
    }
  }

  Future<List<Map<String, Object?>>> _page(
    CatalogKind kind,
    String subKey,
    CatalogFilter filter,
    CatalogSort sort,
    int limit,
    int offset,
    CatalogCursor? after,
  ) async {
    final db = await _db();
    if (db == null) return const [];
    final stopwatch = kDebugMode ? (Stopwatch()..start()) : null;
    try {
      var searchIndex = false;
      if (_isSearching(filter)) {
        try {
          await _ensureSearchIndex(db);
          searchIndex = true;
        } catch (_) {
          // Sans l'index, la recherche reste correcte mais parcourt la table.
        }
        // Index en mémoire prêt : filtre, tri et pagination n'ouvrent plus la
        // base que pour les lignes de la page. Sinon, la requête SQL sert
        // d'ici là et la construction démarre en arrière-plan.
        if (searchIndex) {
          var memory = _memoryIndexFor(db, kind, subKey);
          if (memory == null) {
            // Construction en cours : une requête SQL de plus (2,6 à 3,4 s
            // chacune sur la TV, mesuré) ne ferait que doubler le travail de
            // l'unique thread SQLite. On attend l'index, puis la frappe est
            // servie en mémoire.
            final building = _memoryBuilds['${kind.index}|$subKey'];
            if (building != null) {
              await building.timeout(
                const Duration(seconds: 60),
                onTimeout: () {},
              );
              memory = _memoryIndexFor(db, kind, subKey);
            }
          }
          if (memory != null) {
            final ids = memory.pageIds(
              filter,
              sort,
              limit: limit,
              offset: offset,
              after: after,
            );
            return await _timed(
              'page:${kind.name}:${sort.name}:memory:ids=${ids.length}',
              () => _rowsByIds(db, kind, subKey, ids),
            );
          }
        }
      }
      Future<List<Map<String, Object?>>> run(bool indexed) {
        final query = _pageQuery(
          kind,
          subKey,
          filter,
          sort,
          limit,
          offset,
          after,
          searchIndex: indexed,
        );
        unawaited(
          _explainOnce(
            db,
            'page:${kind.name}:${sort.name}:cursor=${after != null}:'
            'cat=${filter.categoryId.isNotEmpty}:hid=${filter.hiddenCategories.isNotEmpty}:'
            'search=$indexed',
            query.sql,
            query.args,
          ),
        );
        return _timed(
          'page:${kind.name}:${sort.name}:cursor=${after != null}:'
          'cat=${filter.categoryId.isNotEmpty}:hid=${filter.hiddenCategories.length}:'
          'ids=${filter.hiddenContentIds.length}:adult=${filter.hideAdultContent}:'
          'viol=${filter.hideViolentContent}:q=${filter.query.isNotEmpty}',
          () => db.rawQuery(query.sql, query.args),
        );
      }

      try {
        return await run(searchIndex);
      } catch (_) {
        if (!searchIndex) rethrow;
        return await run(false);
      }
    } catch (error) {
      LoggerService.instance.error(
        'CatalogDb : lecture de page impossible (${error.runtimeType})',
        tag: 'db',
      );
      return const [];
    } finally {
      if (stopwatch != null) {
        debugPrint(
          'CATALOG_PAGE kind=${kind.name} sort=${sort.name} '
          'cursor=${after != null} durationUs=${stopwatch.elapsedMicroseconds}',
        );
      }
    }
  }

  static bool _isSearching(CatalogFilter filter) =>
      filter.query.trim().isNotEmpty;

  /// Index couvrant la recherche : tout ce que lisent le filtre, le tri et le
  /// curseur d'une page y figure, donc la requête n'ouvre aucune ligne de la
  /// table (≈ 2 Ko chacune, `full_json` compris) hors des 72 de la page.
  static const String _createSearchIndex =
      'CREATE INDEX IF NOT EXISTS $_searchIndexName ON items(kind, sub_key, '
      'category_id, search_key, sort_added, title_key, rating, year, '
      'is_adult, is_violent)';
  static const String _searchIndexName = 'idx_items_search';

  Database? _searchIndexDb;
  Future<void>? _searchIndexReady;

  /// Crée l'index à la première recherche plutôt qu'à l'ouverture de la base :
  /// sa construction (une dizaine de secondes sur la TV, mesurée pour des index
  /// voisins) ne retarde ainsi pas le démarrage. Les écrans l'amorcent dès que
  /// l'utilisateur ouvre le clavier : elle s'achève pendant la saisie. Avec
  /// [kind] et [subKey], la copie en mémoire du catalogue est aussi chargée.
  Future<void> prepareSearch({CatalogKind? kind, String? subKey}) async {
    final db = await _db();
    if (db == null) return;
    try {
      await _ensureSearchIndex(db);
      if (kind != null && subKey != null) {
        await _startMemoryBuild(db, kind, subKey);
      }
    } catch (_) {
      // La recherche retombe sur le parcours de la table.
    }
  }

  // ── Copie en mémoire des colonnes de recherche ──────────────────────────
  final Map<String, CatalogMemoryIndex> _memory = {};
  final Map<String, Future<void>> _memoryBuilds = {};
  final Map<String, int> _memoryFailedAt = {};

  /// Désactive la recherche en mémoire (comparer avec le chemin SQL).
  @visibleForTesting
  bool memorySearchEnabled = true;

  /// Retarde la construction de la copie en mémoire (tester l'attente d'une
  /// construction en cours).
  @visibleForTesting
  Future<void> Function()? memoryBuildGateForTesting;

  /// Copie à jour, ou `null` (et chargement lancé en arrière-plan).
  CatalogMemoryIndex? _memoryIndexFor(
    Database db,
    CatalogKind kind,
    String subKey,
  ) {
    if (!memorySearchEnabled) return null;
    final key = '${kind.index}|$subKey';
    final ready = _memory[key];
    if (ready != null && ready.revision == revision.value) return ready;
    unawaited(_startMemoryBuild(db, kind, subKey));
    return null;
  }

  /// Vrai si la recherche de ce catalogue se fait en mémoire.
  @visibleForTesting
  bool memoryIndexReady(CatalogKind kind, String subKey) {
    final ready = _memory['${kind.index}|$subKey'];
    return ready != null && ready.revision == revision.value;
  }

  Future<void> _startMemoryBuild(Database db, CatalogKind kind, String subKey) {
    final key = '${kind.index}|$subKey';
    final ready = _memory[key];
    if (ready != null && ready.revision == revision.value) {
      return Future<void>.value();
    }
    if (_memoryFailedAt[key] == revision.value) return Future<void>.value();
    return _memoryBuilds[key] ??=
        _buildMemory(db, kind, subKey, key).whenComplete(() {
      // Bloc, pas expression : renvoyer la future retirée la ferait s'attendre
      // elle-même.
      _memoryBuilds.remove(key);
    });
  }

  Future<void> _buildMemory(
    Database db,
    CatalogKind kind,
    String subKey,
    String key,
  ) async {
    final capturedRevision = revision.value;
    try {
      await memoryBuildGateForTesting?.call();
      await _ensureSearchIndex(db);
      final groups = await _timed(
        'memoryIndex:${kind.name}',
        () => db.rawQuery(
          'SELECT ${CatalogMemoryIndex.packedColumns} FROM items '
          'INDEXED BY $_searchIndexName WHERE $_generationClause '
          'GROUP BY category_id',
          [kind.index, kind.index, subKey],
        ),
      );
      final watch = Stopwatch()..start();
      final index = await CatalogMemoryIndex.fromPacked(
        groups,
        revision: capturedRevision,
      );
      _memory[key] = index;
      if (index.length > 0) {
        logDiag('DBQ memoryIndex ${kind.name} rows=${index.length} '
            'groups=${groups.length} built ms=${watch.elapsedMilliseconds}');
      }
    } catch (error) {
      _memoryFailedAt[key] = capturedRevision;
      LoggerService.instance.error(
        'CatalogDb : index mémoire impossible (${error.runtimeType})',
        tag: 'db',
      );
    }
  }

  /// Lignes de la page par clé primaire, dans l'ordre des [ids].
  Future<List<Map<String, Object?>>> _rowsByIds(
    Database db,
    CatalogKind kind,
    String subKey,
    List<String> ids,
  ) async {
    if (ids.isEmpty) return const [];
    final rows = await db.rawQuery(
      'SELECT $_pageColumns FROM items WHERE $_generationClause '
      'AND id IN (${List.filled(ids.length, '?').join(',')})',
      [kind.index, kind.index, subKey, ...ids],
    );
    final byId = {for (final r in rows) r['id'] as String: r};
    return [
      for (final id in ids)
        if (byId[id] case final row?) row,
    ];
  }

  Future<void> _ensureSearchIndex(Database db) {
    if (identical(_searchIndexDb, db)) return _searchIndexReady!;
    _searchIndexDb = db;
    return _searchIndexReady = _buildSearchIndex(db);
  }

  Future<void> _buildSearchIndex(Database db) async {
    try {
      await _timed('searchIndex', () => db.execute(_createSearchIndex));
    } catch (_) {
      if (identical(_searchIndexDb, db)) _searchIndexDb = null;
      rethrow;
    }
  }

  static const String _generationClause =
      'kind = ? AND sub_key = '
      '(SELECT COALESCE(data_key, sub_key) FROM meta WHERE kind = ? AND sub_key = ?)';

  static const String _pageColumns = 'id, title, poster, stream_id, ext, year, '
      'genre, rating, category_id, pegi, added, sort_added';

  static ({String sql, List<Object?> args}) _pageQuery(
    CatalogKind kind,
    String subKey,
    CatalogFilter filter,
    CatalogSort sort,
    int limit,
    int offset,
    CatalogCursor? after, {
    bool searchIndex = false,
  }) {
    final q = _where(kind, subKey, filter);
    final cursor = after == null ? null : _after(sort, after);
    const columns = _pageColumns;
    final order = _orderBy(sort);
    final cursorClause = cursor == null ? '' : 'AND ${cursor.clause} ';
    final paging = [
      ...q.args,
      ...?cursor?.args,
      limit,
      after == null ? offset : 0,
    ];
    if (searchIndex && _isSearching(filter)) {
      // Étape 1, sur l'index seul : identifiants de la page, filtrés et triés.
      // Étape 2 : lecture de ces seules lignes par clé primaire. CROSS JOIN
      // impose l'ordre de la jointure : le SQLite de la TV (plus ancien que
      // celui du PC) préférait sinon parcourir tout l'index de tri de la table
      // et tester chaque ligne (13 à 23 s mesurés malgré l'index).
      final qualifiedOrder = order.replaceAllMapped(
        RegExp(r'\b(sort_added|title_key|rating|year|id)\b'),
        (m) => 'i.${m[0]}',
      );
      const qualifiedColumns = 'i.id, i.title, i.poster, i.stream_id, i.ext, '
          'i.year, i.genre, i.rating, i.category_id, i.pegi, i.added, '
          'i.sort_added';
      return (
        sql: 'SELECT $qualifiedColumns FROM '
            '(SELECT id FROM items INDEXED BY $_searchIndexName '
            'WHERE ${q.clause} $cursorClause'
            'ORDER BY $order LIMIT ? OFFSET ?) AS s '
            'CROSS JOIN items AS i ON i.kind = ? AND i.sub_key = '
            '(SELECT COALESCE(data_key, sub_key) FROM meta '
            'WHERE kind = ? AND sub_key = ?) AND i.id = s.id '
            'ORDER BY $qualifiedOrder',
        args: [...paging, kind.index, kind.index, subKey],
      );
    }
    return (
      sql: 'SELECT $columns FROM items WHERE ${q.clause} $cursorClause'
          'ORDER BY $order LIMIT ? OFFSET ?',
      args: paging,
    );
  }

  /// Plan SQLite d'une page du catalogue : sert à vérifier qu'un tri s'appuie
  /// sur un index sans tri temporaire (un tri complet de ~100 000 lignes prenait
  /// ≈ 5 s sur la TV au premier affichage de Films).
  @visibleForTesting
  Future<List<String>> explainPage(
    CatalogKind kind,
    String subKey, {
    CatalogFilter filter = const CatalogFilter(),
    CatalogSort sort = CatalogSort.recentlyAdded,
    CatalogCursor? after,
  }) async {
    final db = await _db();
    if (db == null) return const [];
    final searching = _isSearching(filter);
    if (searching) await _ensureSearchIndex(db);
    final query = _pageQuery(
      kind,
      subKey,
      filter,
      sort,
      72,
      0,
      after,
      searchIndex: searching,
    );
    final rows = await db.rawQuery('EXPLAIN QUERY PLAN ${query.sql}', query.args);
    return [for (final r in rows) r['detail'] as String];
  }

  static ({String clause, List<Object> args}) _after(
    CatalogSort sort,
    CatalogCursor cursor,
  ) {
    final title = cursor.title.toLowerCase();
    if (sort == CatalogSort.title) {
      return (
        clause: '(title_key >= ? AND '
            '(title_key > ? OR (title_key = ? AND id > ?)))',
        args: [title, title, title, cursor.id],
      );
    }
    if (sort == CatalogSort.titleDesc) {
      return (
        clause: '(title_key <= ? AND '
            '(title_key < ? OR (title_key = ? AND id > ?)))',
        args: [title, title, title, cursor.id],
      );
    }
    final (column, value, descending) = switch (sort) {
      CatalogSort.recentlyAdded => ('sort_added', cursor.added, true),
      CatalogSort.recentlyAddedAsc => ('sort_added', cursor.added, false),
      CatalogSort.rating => ('rating', cursor.rating, true),
      CatalogSort.ratingAsc => ('rating', cursor.rating, false),
      CatalogSort.year => ('year', cursor.year, true),
      CatalogSort.yearAsc => ('year', cursor.year, false),
      _ => throw StateError('Tri incompatible avec le curseur'),
    };
    final operator = descending ? '<' : '>';
    return (
      clause: '($column $operator= ? AND ($column $operator ? OR '
          '($column = ? AND (title_key > ? OR '
          '(title_key = ? AND id > ?)))))',
      args: [value, value, value, title, title, cursor.id],
    );
  }

  static String _orderBy(CatalogSort sort) {
    switch (sort) {
      case CatalogSort.recentlyAdded:
        return 'sort_added DESC, title_key ASC, id ASC';
      case CatalogSort.recentlyAddedAsc:
        return 'sort_added ASC, title_key ASC, id ASC';
      case CatalogSort.title:
        return 'title_key ASC, id ASC';
      case CatalogSort.titleDesc:
        return 'title_key DESC, id ASC';
      case CatalogSort.rating:
        return 'rating DESC, title_key ASC, id ASC';
      case CatalogSort.ratingAsc:
        return 'rating ASC, title_key ASC, id ASC';
      case CatalogSort.year:
        return 'year DESC, title_key ASC, id ASC';
      case CatalogSort.yearAsc:
        return 'year ASC, title_key ASC, id ASC';
    }
  }

  static ({String clause, List<Object?> args}) _where(
    CatalogKind kind,
    String subKey,
    CatalogFilter f,
  ) {
    final clause = StringBuffer(_generationClause);
    final args = <Object?>[kind.index, kind.index, subKey];
    if (f.categoryId.isNotEmpty) {
      clause.write(' AND category_id = ?');
      args.add(f.categoryId);
    }
    if (f.hiddenCategories.isNotEmpty) {
      clause.write(
        ' AND category_id NOT IN (${List.filled(f.hiddenCategories.length, '?').join(',')})',
      );
      args.addAll(f.hiddenCategories);
    }
    if (f.hideAdultContent) clause.write(' AND is_adult = 0');
    if (f.hideViolentContent) clause.write(' AND is_violent = 0');
    if (f.hiddenContentIds.isNotEmpty) {
      clause.write(
        ' AND id NOT IN (${List.filled(f.hiddenContentIds.length, '?').join(',')})',
      );
      args.addAll(f.hiddenContentIds);
    }
    final ids = f.onlyIds;
    if (ids != null) {
      if (ids.isEmpty) {
        clause.write(' AND 0');
      } else {
        clause.write(' AND id IN (${List.filled(ids.length, '?').join(',')})');
        args.addAll(ids);
      }
    }
    final q = f.query.trim().toLowerCase();
    if (q.isNotEmpty) {
      clause.write(" AND search_key LIKE ? ESCAPE '\\'");
      args.add('%${_escapeLike(q)}%');
    }
    return (clause: clause.toString(), args: args);
  }

  static String _escapeLike(String s) =>
      s.replaceAll('\\', '\\\\').replaceAll('%', '\\%').replaceAll('_', '\\_');

  static int _asInt(Object? v) => v is num ? v.toInt() : 0;

  static DateTime? _date(Object? v) {
    final seconds = _asInt(v);
    return seconds <= 0
        ? null
        : DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
  }
}
