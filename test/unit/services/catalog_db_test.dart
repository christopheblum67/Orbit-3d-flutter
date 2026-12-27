import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_3d_flutter/models/movie.dart';
import 'package:orbit_3d_flutter/models/cast.dart';
import 'package:orbit_3d_flutter/models/series.dart';
import 'package:orbit_3d_flutter/providers/content_filter_provider.dart';
import 'package:orbit_3d_flutter/services/catalog_db.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Movie _movie(
  String id,
  String title, {
  String genre = '',
  int year = 2000,
  double rating = 5,
  String category = 'c1',
  DateTime? added,
  String description = 'desc',
  String pegi = '',
}) {
  return Movie(
    id: id,
    title: title,
    description: description,
    posterUrl: 'p$id',
    year: year,
    genre: genre,
    director: '',
    rating: rating,
    pegi: pegi,
    streamId: 's$id',
    containerExtension: 'mkv',
    categoryId: category,
    addedDate: added,
  );
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory dir;
  late CatalogDb db;
  const sub = 'http://x|u';

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('catalog_db_test');
    db = CatalogDb.forTesting('${dir.path}\\t.db');
    await db.replaceMovies(sub, 'sig1', [
      _movie(
        '1',
        'Alpha',
        genre: 'Action',
        year: 2001,
        rating: 7,
        added: DateTime.utc(2024, 1, 1),
      ),
      _movie(
        '2',
        'Bravo',
        genre: 'Drame',
        year: 2010,
        rating: 9,
        category: 'c2',
        added: DateTime.utc(2024, 3, 1),
      ),
      _movie(
        '3',
        'Charlie',
        genre: 'Action',
        year: 1999,
        rating: 3,
        added: DateTime.utc(2024, 2, 1),
      ),
    ]);
  });

  tearDown(() async {
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  });

  test('hasData / isCurrent / count', () async {
    expect(await db.hasData(CatalogKind.vod, sub), isTrue);
    expect(await db.hasData(CatalogKind.series, sub), isFalse);
    expect(await db.isCurrent(CatalogKind.vod, sub, 'sig1'), isTrue);
    expect(await db.isCurrent(CatalogKind.vod, sub, 'autre'), isFalse);
    expect(await db.count(CatalogKind.vod, sub), 3);
  });

  test('warmUp opens the database before the first query and never throws',
      () async {
    final coldPath = '${dir.path}\\cold.db';
    final cold = CatalogDb.forTesting(coldPath);
    expect(File(coldPath).existsSync(), isFalse);

    await cold.warmUp();

    expect(File(coldPath).existsSync(), isTrue);
    expect(cold.isAvailable, isTrue);
    await cold.warmUp();
    expect(cold.isAvailable, isTrue);
    await cold.closeForTesting();

    // Un dossier à la place du fichier : l'ouverture échoue sans exception.
    final broken = CatalogDb.forTesting(dir.path);
    await broken.warmUp();
    expect(broken.isAvailable, isFalse);
    await broken.warmUp();
  });

  group('comptages mémorisés', () {
    // Un comptage parcourt le catalogue (jusqu'à 5 s sur la TV) sur l'unique
    // thread SQLite natif, que partage le cache d'images : il n'est recalculé
    // qu'après une réécriture du catalogue ou un changement de filtre.
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('ne sont recalculés que pour une nouvelle génération', () async {
      final counts = await db.categoryCounts(CatalogKind.vod, sub);
      expect(counts, {'c1': 2, 'c2': 1});
      expect(await db.count(CatalogKind.vod, sub), 3);

      // Ligne retirée à l'insu de la génération : seul un recalcul le verrait.
      final raw = await databaseFactory.openDatabase(
        '${dir.path}\\t.db',
        options: OpenDatabaseOptions(singleInstance: false),
      );
      await raw.delete('items', where: 'id = ?', whereArgs: ['1']);
      await raw.close();
      expect(await db.categoryCounts(CatalogKind.vod, sub), counts);
      expect(await db.count(CatalogKind.vod, sub), 3);

      // Un autre filtre n'hérite pas du résultat mémorisé.
      expect(
        await db.categoryCounts(
          CatalogKind.vod,
          sub,
          hiddenCategories: {'c2'},
        ),
        {'c1': 1},
      );

      await db.replaceMovies(sub, 'sig2', [_movie('9', 'Zulu')]);
      expect(await db.categoryCounts(CatalogKind.vod, sub), {'c1': 1});
      expect(await db.count(CatalogKind.vod, sub), 1);
    });
  });

  group('index des pages', () {
    // Sans index couvrant tout le ORDER BY, la première page de Films triait
    // ≈ 100 000 lignes (≈ 5 s sur la TV).
    Future<void> expectIndexed(List<String> plan, String index) {
      final text = plan.join(' | ');
      expect(text, contains(index), reason: text);
      expect(text, isNot(contains('TEMP B-TREE')), reason: text);
      return Future<void>.value();
    }

    test('tri par défaut, page suivante et catégorie sans tri temporaire',
        () async {
      await expectIndexed(
        await db.explainPage(CatalogKind.vod, sub),
        'idx_items_added_full',
      );
      await expectIndexed(
        await db.explainPage(
          CatalogKind.vod,
          sub,
          after: const CatalogCursor(
            id: '1',
            title: 'Alpha',
            added: 1700000000,
            rating: 7,
            year: 2001,
          ),
        ),
        'idx_items_added_full',
      );
      await expectIndexed(
        await db.explainPage(
          CatalogKind.vod,
          sub,
          filter: const CatalogFilter(categoryId: 'c1'),
        ),
        'idx_items_cat_added',
      );
    });

    /// Base telle qu'une ancienne version de l'application la laissait.
    Future<List<String>> upgradedIndexes({
      required int version,
      required List<String> indexes,
    }) async {
      final path = '${dir.path}\\v$version.db';
      final old = await databaseFactory.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: version,
          onCreate: (db, _) async {
            await db.execute('''
              CREATE TABLE items (
                kind INTEGER NOT NULL, sub_key TEXT NOT NULL, id TEXT NOT NULL,
                title TEXT NOT NULL, title_key TEXT NOT NULL,
                search_key TEXT NOT NULL, poster TEXT NOT NULL,
                year INTEGER NOT NULL, genre TEXT NOT NULL,
                rating REAL NOT NULL, category_id TEXT NOT NULL, pegi TEXT,
                added INTEGER NOT NULL, sort_added INTEGER NOT NULL,
                stream_id TEXT NOT NULL DEFAULT '', ext TEXT NOT NULL DEFAULT '',
                is_adult INTEGER NOT NULL DEFAULT -1,
                is_violent INTEGER NOT NULL DEFAULT -1,
                full_json TEXT NOT NULL DEFAULT '',
                source_order INTEGER NOT NULL DEFAULT -1,
                PRIMARY KEY (kind, sub_key, id)
              ) WITHOUT ROWID''');
            for (final index in indexes) {
              await db.execute('CREATE INDEX $index');
            }
            await db.execute('''
              CREATE TABLE meta (
                kind INTEGER NOT NULL, sub_key TEXT NOT NULL,
                signature TEXT NOT NULL, count INTEGER NOT NULL,
                updated_at INTEGER NOT NULL, data_key TEXT,
                classification_version INTEGER NOT NULL DEFAULT 0,
                PRIMARY KEY (kind, sub_key))''');
            await db.execute('''
              CREATE TABLE pending_cleanup (
                kind INTEGER NOT NULL, data_key TEXT NOT NULL,
                PRIMARY KEY (kind, data_key)) WITHOUT ROWID''');
          },
        ),
      );
      await old.close();

      final upgraded = CatalogDb.forTesting(path);
      await upgraded.explainPage(CatalogKind.vod, sub);

      final raw = await databaseFactory.openDatabase(path);
      final names = [
        for (final row in await raw.rawQuery(
          "SELECT name FROM sqlite_master WHERE type = 'index'",
        ))
          row['name'] as String,
      ];
      await raw.close();
      return names;
    }

    const common = [
      'idx_items_title ON items(kind, sub_key, title_key)',
      'idx_items_cat_title ON items(kind, sub_key, category_id, title_key, id)',
      'idx_items_source_order ON items(kind, sub_key, source_order)',
    ];

    test('une base v8 reçoit les index couvrants, garde le comptage étroit',
        () async {
      final names = await upgradedIndexes(version: 8, indexes: [
        'idx_items_cat ON items(kind, sub_key, category_id)',
        'idx_items_added ON items(kind, sub_key, sort_added DESC)',
        ...common,
      ]);
      expect(
        names,
        containsAll(
          ['idx_items_added_full', 'idx_items_cat_added', 'idx_items_cat'],
        ),
      );
      expect(names, isNot(contains('idx_items_added')));
    });

    test('une base v9 retrouve l\'index étroit des comptages de catégories',
        () async {
      // Les versions 1.0.61-1.0.62 l'avaient supprimé : le comptage par
      // catégorie passait de quelques centaines de ms à 5,1 s sur la TV.
      final names = await upgradedIndexes(version: 9, indexes: [
        'idx_items_added_full ON items(kind, sub_key, sort_added DESC, title_key, id)',
        'idx_items_cat_added ON items(kind, sub_key, category_id, sort_added DESC, title_key, id)',
        ...common,
      ]);
      expect(names, contains('idx_items_cat'));
    });
  });

  test('only a complete classified generation matches the cached source',
      () async {
    final bytes = Uint8List.fromList(utf8.encode('[{"id":"a"},{"id":"b"}]'));
    final other = Uint8List.fromList(utf8.encode('[{"id":"a"},{"id":"c"}]'));
    final items = [_movie('a', 'A'), _movie('b', 'B')];
    await db.replaceMovies(
        sub, CatalogDb.signatureOf(bytes, items.length), items,);
    expect(await db.matchesCompleteSource(CatalogKind.vod, sub, bytes), isTrue);
    final digest = sha256.convert(bytes).toString();
    expect(
        await db.matchesCompleteDigest(CatalogKind.vod, sub, digest), isTrue,);
    expect(
        await db.matchesCompleteDigest(
            CatalogKind.vod, sub, sha256.convert(other).toString(),),
        isFalse,);
    expect(
        await db.matchesCompleteSource(CatalogKind.vod, sub, other), isFalse,);
    expect(await db.matchesCompleteSource(CatalogKind.series, sub, bytes),
        isFalse,);
    expect(await db.matchesCompleteSource(CatalogKind.vod, 'another', bytes),
        isFalse,);
    final duplicates = [_movie('a', 'A'), _movie('a', 'A2')];
    await db.replaceMovies(
      sub,
      CatalogDb.signatureOf(bytes, duplicates.length),
      duplicates,
    );
    expect(
        await db.matchesCompleteSource(CatalogKind.vod, sub, bytes), isFalse,);
    expect(
        await db.matchesCompleteDigest(CatalogKind.vod, sub, digest), isFalse,);
  });

  test('full catalog batches retain descriptions, order and filters', () async {
    final items = [
      _movie('a', 'A', description: 'Action in the synopsis'),
      _movie('b', 'B', category: 'blocked'),
      _movie('c', 'C', description: 'Third description'),
    ];
    await db.replaceMovies(
      sub,
      CatalogDb.signatureOf(Uint8List.fromList(utf8.encode('full')), items.length),
      items,
    );
    final batches = <List<Movie>>[];
    final complete = await db.visitMovies(
      sub,
      filter: const CatalogFilter(hiddenCategories: {'blocked'}),
      batchSize: 1,
      onBatch: (batch) async => batches.add(batch),
    );
    expect(complete, isTrue);
    expect(batches.map((batch) => batch.single.id), ['a', 'c']);
    expect(batches.first.single.description, 'Action in the synopsis');
    expect(batches.last.single.description, 'Third description');
  });

  test('full batch traversal rejects a replaced generation', () async {
    final items = [_movie('a', 'A'), _movie('b', 'B')];
    String signature(String value, int count) =>
        CatalogDb.signatureOf(Uint8List.fromList(utf8.encode(value)), count);
    await db.replaceMovies(sub, signature('old', items.length), items);
    var changed = false;
    final complete = await db.visitMovies(
      sub,
      filter: const CatalogFilter(),
      batchSize: 1,
      onBatch: (batch) async {
        if (!changed) {
          changed = true;
          final replacement = [_movie('new', 'New')];
          await db.replaceMovies(
              sub, signature('new', replacement.length), replacement,);
        }
      },
    );
    expect(changed, isTrue);
    expect(complete, isFalse);
  });

  test('full batch traversal propagates callback errors', () async {
    final items = [_movie('a', 'A')];
    await db.replaceMovies(
      sub,
      CatalogDb.signatureOf(Uint8List.fromList(utf8.encode('one')), 1),
      items,
    );
    await expectLater(
      db.visitMovies(
        sub,
        filter: const CatalogFilter(),
        onBatch: (_) async => throw StateError('scoring failed'),
      ),
      throwsStateError,
    );
  });

  test('compact catalog preserves source order and applies parental filters',
      () async {
    final items = [
      for (var i = 0; i < 1002; i++)
        _movie('$i', 'Film $i',
            category: i == 500 ? 'blocked' : 'visible',
            description: i == 700 ? 'Scène gore' : 'description',),
    ];
    final bytes = Uint8List.fromList(utf8.encode('compact test'));
    await db.replaceMovies(
      sub,
      CatalogDb.signatureOf(bytes, items.length),
      items,
    );
    final compact = await db.compactMovies(
      sub,
      filter: const CatalogFilter(
        hiddenCategories: {'blocked'},
        hiddenContentIds: {'800'},
        hideViolentContent: true,
      ),
    );
    expect(compact, isNotNull);
    expect(compact!.length, 999);
    expect(compact.first.id, '0');
    expect(compact.first.streamId, 's0');
    expect(compact.first.containerExtension, 'mkv');
    expect(compact.last.id, '1001');
    expect(compact.any((item) => {'500', '700', '800'}.contains(item.id)),
        isFalse,);
    expect(
        compact.map((item) => item.id),
        orderedEquals([
          for (var i = 0; i < 1002; i++)
            if (i != 500 && i != 700 && i != 800) '$i',
        ]),);
  });

  test('compact reads walk the primary key, not an index of random lookups',
      () async {
    // Paginer par source_order faisait un accès aléatoire par ligne dans la
    // table : 3 s par lot de 1 000 lignes sur la TV, 100 000 films en plus de
    // cinq minutes (Favoris restait sur « Chargement… »).
    for (final hidden in [
      const <String>{},
      {for (var i = 0; i < 107; i++) 'h$i'},
    ]) {
      final plan = (await db.explainCompact(
        CatalogKind.vod,
        sub,
        filter: CatalogFilter(hiddenCategories: hidden),
      ))
          .join(' | ');
      expect(plan, contains('USING PRIMARY KEY'), reason: plan);
      expect(plan, isNot(contains('idx_items_source_order')), reason: plan);
      expect(plan, isNot(contains('TEMP B-TREE')), reason: plan);
    }
  });

  test('compact catalog rejects an incomplete generation', () async {
    final bytes = Uint8List.fromList(utf8.encode('duplicate test'));
    final items = [_movie('a', 'First'), _movie('a', 'Second')];
    await db.replaceMovies(
        sub, CatalogDb.signatureOf(bytes, items.length), items,);
    expect(await db.compactMovies(sub, filter: const CatalogFilter()), isNull);
  });

  test('compact catalog stops between batches when its consumer is gone',
      () async {
    final items = [for (var i = 0; i < 1001; i++) _movie('$i', 'Film $i')];
    final bytes = Uint8List.fromList(utf8.encode('cancel compact test'));
    await db.replaceMovies(
      sub,
      CatalogDb.signatureOf(bytes, items.length),
      items,
    );
    var checks = 0;
    expect(
      await db.compactMovies(
        sub,
        filter: const CatalogFilter(),
        stillValid: () => ++checks == 1,
      ),
      isNull,
    );
    expect(checks, 2);
  });

  test('enrichment selects visible missing metadata in source order', () async {
    final items = [
      _movie('z', 'First').copyWith(posterUrl: ''),
      _movie('a', 'Hidden', description: 'Scène gore').copyWith(posterUrl: ''),
      _movie('b', 'Category', category: 'blocked').copyWith(rating: 0),
      _movie('c', 'Already complete'),
      _movie('d', 'Second').copyWith(rating: 0),
    ];
    final bytes = Uint8List.fromList(utf8.encode('catalog'));
    await db.replaceMovies(
        sub, CatalogDb.signatureOf(bytes, items.length), items,);
    final candidates = await db.moviesNeedingEnrichment(
      sub,
      filter: const CatalogFilter(
        hideViolentContent: true,
        hiddenCategories: {'blocked'},
      ),
    );
    expect(candidates?.map((item) => item.id).toList(), ['z', 'd']);
    await db.replaceMovies(sub, 'legacy', items);
    expect(
      await db.moviesNeedingEnrichment(sub, filter: const CatalogFilter()),
      isNull,
    );
  });

  test('SQLite preserves parental decisions including description and IDs',
      () async {
    final movies = [
      _movie('a', 'Family', category: 'c1'),
      _movie('b', 'Restricted', category: 'c1', description: 'Scène explicite'),
      _movie('c', 'Night', category: 'c2', description: 'Scène gore'),
      _movie('d', 'Rated', category: 'c2', pegi: 'NC-17'),
      _movie('e', 'Hidden manually', category: 'c1'),
    ];
    final series = [
      for (final m in movies)
        Series(
          id: m.id,
          title: m.title,
          description: m.description,
          coverUrl: '',
          year: m.year,
          genre: m.genre,
          director: '',
          rating: 0,
          pegi: m.pegi,
          episodes: const [],
          categoryId: m.categoryId,
        ),
    ];
    await db.replaceMovies(sub, 'parental-movies', movies);
    await db.replaceSeries(sub, 'parental-series', series);
    expect(await db.hasClassifiedData(CatalogKind.vod, sub), isTrue);
    for (final adult in [false, true]) {
      for (final violent in [false, true]) {
        final content = ContentFilter(
          hiddenContentIds: const {'e'},
          hideAdultContent: adult,
          hideViolentContent: violent,
        );
        final filter = CatalogFilter(
          hiddenContentIds: content.hiddenContentIds,
          hideAdultContent: adult,
          hideViolentContent: violent,
        );
        final expectedMovies =
            content.visibleList(movies).map((m) => m.id).toSet();
        final expectedSeries =
            content.visibleList(series).map((s) => s.id).toSet();
        expect(
            (await db.queryMovies(sub, filter: filter))
                .map((m) => m.id)
                .toSet(),
            expectedMovies,);
        expect(
            (await db.querySeries(sub, filter: filter))
                .map((s) => s.id)
                .toSet(),
            expectedSeries,);
        expect(await db.count(CatalogKind.vod, sub, filter: filter),
            expectedMovies.length,);
        final counts =
            await db.categoryCounts(CatalogKind.vod, sub, filter: filter);
        expect(
            counts.values.fold<int>(0, (a, b) => a + b), expectedMovies.length,);
      }
    }
  });

  test(
      'full catalog records are restored on demand from the published generation',
      () async {
    final movie =
        _movie('rich', 'Film', description: 'Synopsis complet').copyWith(
      cast: [
        Actor(
            id: 'actor',
            name: 'Acteur',
            character: 'Rôle',
            profilePath: '/actor',
            order: 2,
            isGuestStar: true,
            source: ActorSource.tmdb,),
      ],
      crew: [
        CrewMember(
            id: 'crew',
            name: 'Réalisateur',
            job: 'Director',
            department: 'Directing',
            profilePath: '/crew',
            order: 1,),
      ],
      keywords: ['mot'],
      runtime: 120,
      budget: 123,
      revenue: 456,
      productionCompanies: ['Studio'],
      trailerUrl: 'trailer',
      backdropUrl: 'backdrop',
      tmdbId: 7,
      imdbId: 'tt7',
    );
    final series = Series(
      id: 'series',
      title: 'Série',
      description: 'Synopsis série',
      coverUrl: 'cover',
      year: 2020,
      genre: 'Drame',
      director: 'A',
      rating: 7,
      pegi: '12',
      categoryId: 'c2',
      episodes: [
        Episode(
            id: 'ep',
            title: 'Épisode',
            season: 1,
            episodeNumber: 2,
            streamId: 'raw-reference',),
      ],
      lastModifiedDate: DateTime.utc(2024),
    );
    await db.replaceMovies(sub, 'rich-movie', [movie]);
    await db.replaceSeries(sub, 'rich-series', [series]);
    final summary = (await db.queryMovies(sub)).single;
    expect(summary.isCatalogSummary, isTrue);
    expect(summary.description, isEmpty);
    final restored = (await db.fullMovie(sub, movie.id))!;
    expect(restored.isCatalogSummary, isFalse);
    expect(restored.description, movie.description);
    expect(restored.streamId, movie.streamId);
    expect(restored.containerExtension, movie.containerExtension);
    expect(restored.cast.single.source, ActorSource.tmdb);
    expect(restored.cast.single.isGuestStar, isTrue);
    expect(restored.crew.single.job, 'Director');
    expect(restored.keywords, ['mot']);
    expect(restored.productionCompanies, ['Studio']);
    expect(restored.runtime, 120);
    expect(restored.budget, 123);
    expect(restored.revenue, 456);
    expect(restored.trailerUrl, 'trailer');
    expect(restored.backdropUrl, 'backdrop');
    expect(restored.tmdbId, 7);
    expect(restored.imdbId, 'tt7');
    final restoredSeries = (await db.fullSeries(sub, series.id))!;
    expect(restoredSeries.description, series.description);
    expect(restoredSeries.episodes.single.streamReference, 'raw-reference');
    expect(restoredSeries.lastModifiedDate, series.lastModifiedDate);
    expect(await db.fullMovie('other-subscription', movie.id), isNull);
  });

  test('tris', () async {
    Future<List<String>> ids(CatalogSort s) async =>
        (await db.queryMovies(sub, sort: s)).map((m) => m.id).toList();
    expect(await ids(CatalogSort.title), ['1', '2', '3']);
    expect(await ids(CatalogSort.titleDesc), ['3', '2', '1']);
    expect(await ids(CatalogSort.rating), ['2', '1', '3']);
    expect(await ids(CatalogSort.ratingAsc), ['3', '1', '2']);
    expect(await ids(CatalogSort.year), ['2', '1', '3']);
    expect(await ids(CatalogSort.yearAsc), ['3', '1', '2']);
    expect(await ids(CatalogSort.recentlyAdded), ['2', '3', '1']);
    expect(await ids(CatalogSort.recentlyAddedAsc), ['1', '3', '2']);
  });

  test('pagination par curseur respecte tous les tris et les doublons',
      () async {
    final movies = [
      _movie(
        'a',
        'Même titre',
        year: 2000,
        rating: 7,
        added: DateTime.utc(2024),
      ),
      _movie(
        'b',
        'Même titre',
        year: 2000,
        rating: 7,
        added: DateTime.utc(2024),
      ),
      _movie('c', 'Autre', year: 2001, rating: 7, added: DateTime.utc(2023)),
      _movie('d', 'Dernier', year: 2000, rating: 9, added: DateTime.utc(2024)),
      _movie('e', 'Exclu', category: 'c2'),
    ];
    await db.replaceMovies(sub, 'cursor', movies);
    final series = [
      for (final m in movies)
        Series(
          id: m.id,
          title: m.title,
          description: '',
          coverUrl: m.posterUrl,
          year: m.year,
          genre: m.genre,
          director: '',
          rating: m.rating,
          pegi: '',
          episodes: const [],
          categoryId: m.categoryId,
          addedDate: m.addedDate,
        ),
    ];
    await db.replaceSeries(sub, 'cursor', series);
    const filter = CatalogFilter(categoryId: 'c1');
    for (final sort in CatalogSort.values) {
      final expectedMovies =
          await db.queryMovies(sub, filter: filter, sort: sort);
      final expectedSeries =
          await db.querySeries(sub, filter: filter, sort: sort);
      final movieIds = <String>[];
      final seriesIds = <String>[];
      CatalogCursor? movieCursor;
      CatalogCursor? seriesCursor;
      for (var i = 0; i < 5; i++) {
        final page = await db.queryMovies(
          sub,
          filter: filter,
          sort: sort,
          limit: 1,
          after: movieCursor,
        );
        if (page.isEmpty) break;
        movieIds.add(page.single.id);
        movieCursor = CatalogCursor.fromMovie(page.single);
      }
      for (var i = 0; i < 5; i++) {
        final page = await db.querySeries(
          sub,
          filter: filter,
          sort: sort,
          limit: 1,
          after: seriesCursor,
        );
        if (page.isEmpty) break;
        seriesIds.add(page.single.id);
        seriesCursor = CatalogCursor.fromSeries(page.single);
      }
      expect(movieIds, expectedMovies.map((m) => m.id), reason: sort.name);
      expect(seriesIds, expectedSeries.map((s) => s.id), reason: sort.name);
    }
  });

  test('le plan SQLite utilise l’index catégorie et titre', () async {
    final raw = await openDatabase('${dir.path}\\t.db', readOnly: true);
    final plan = await raw.rawQuery(
      'EXPLAIN QUERY PLAN SELECT id FROM items '
      'WHERE kind = ? AND sub_key = ? AND category_id = ? '
      'AND title_key >= ? AND '
      '(title_key > ? OR (title_key = ? AND id > ?)) '
      'ORDER BY title_key, id LIMIT ?',
      [0, sub, 'c1', 'alpha', 'alpha', 'alpha', '1', 72],
    );
    expect(
      plan.map((row) => row['detail']).join(' '),
      contains('idx_items_cat_title'),
    );
  });

  test('filtres : catégorie, recherche, ids, masquage, pagination', () async {
    final cat = await db.queryMovies(
      sub,
      filter: const CatalogFilter(categoryId: 'c2'),
    );
    expect(cat.map((m) => m.id), ['2']);

    final search = await db.queryMovies(
      sub,
      filter: const CatalogFilter(query: 'action'),
      sort: CatalogSort.title,
    );
    expect(search.map((m) => m.id), ['1', '3']);

    final only = await db.queryMovies(
      sub,
      filter: const CatalogFilter(onlyIds: {'3'}),
    );
    expect(only.map((m) => m.id), ['3']);
    expect(
      await db.queryMovies(sub, filter: const CatalogFilter(onlyIds: {})),
      isEmpty,
    );

    final hidden = await db.queryMovies(
      sub,
      filter: const CatalogFilter(hiddenCategories: {'c2'}),
    );
    expect(hidden.length, 2);

    final page = await db.queryMovies(
      sub,
      sort: CatalogSort.title,
      limit: 2,
      offset: 2,
    );
    expect(page.map((m) => m.id), ['3']);
  });

  group('recherche', () {
    // La recherche passe par un index couvrant créé à la première requête :
    // le résultat doit rester celui du parcours de la table (filtre, tri,
    // pagination par décalage ou par curseur).
    const words = ['Matrix', 'Batman', 'Alien', 'Avatar', 'Heat', 'Gladiator'];
    const genres = ['Action', 'Drame', 'Comédie'];
    final movies = [
      for (var i = 0; i < 48; i++)
        _movie(
          'm${i.toString().padLeft(2, '0')}',
          '${words[i % words.length]} ${i % 5} ${words[(i * 7) % words.length]}',
          genre: genres[i % genres.length],
          year: 1990 + (i * 3) % 30,
          rating: (i * 37 % 10).toDouble(),
          category: 'c${i % 3}',
          added: i % 4 == 0 ? null : DateTime.utc(2024, 1, 1 + i % 20),
        ),
    ];
    bool matches(Movie m, String query) =>
        '${m.title.toLowerCase()}\u0001${m.genre.toLowerCase()}'
            .contains(query);

    setUp(() => db.replaceMovies(sub, 'search', movies));

    Future<List<String>> pages(
      CatalogSort sort,
      CatalogFilter filter, {
      required bool cursor,
    }) async {
      final ids = <String>[];
      Movie? last;
      while (true) {
        final page = await db.queryMovies(
          sub,
          filter: filter,
          sort: sort,
          limit: 5,
          offset: cursor ? 0 : ids.length,
          after: cursor && last != null ? CatalogCursor.fromMovie(last) : null,
        );
        ids.addAll(page.map((m) => m.id));
        if (page.length < 5) return ids;
        last = page.last;
      }
    }

    for (final memory in [false, true]) {
      final mode = memory ? 'index mémoire' : 'SQL';
      test('même résultat que le parcours de la table, pour chaque tri ($mode)',
          () async {
        db.memorySearchEnabled = memory;
        if (memory) {
          await db.prepareSearch(kind: CatalogKind.vod, subKey: sub);
          expect(db.memoryIndexReady(CatalogKind.vod, sub), isTrue);
        }
        for (final sort in CatalogSort.values) {
          for (final category in const ['', 'c1']) {
            for (final query in const ['a', 'ma', 'action', 'inconnu']) {
              final everything = await pages(
                sort,
                CatalogFilter(categoryId: category),
                cursor: false,
              );
              final byId = {for (final m in movies) m.id: m};
              final expected = [
                for (final id in everything)
                  if (matches(byId[id]!, query)) id,
              ];
              final filter = CatalogFilter(categoryId: category, query: query);
              final reason = '${sort.name} cat=$category q=$query ($mode)';
              expect(await pages(sort, filter, cursor: false), expected,
                  reason: reason,);
              expect(await pages(sort, filter, cursor: true), expected,
                  reason: '$reason (curseur)',);
            }
          }
        }
      });

      test('le filtre de contenu et les ids masqués s’appliquent aussi ($mode)',
          () async {
        db.memorySearchEnabled = memory;
        if (memory) {
          await db.prepareSearch(kind: CatalogKind.vod, subKey: sub);
        }
        final all = await db.queryMovies(
          sub,
          filter: const CatalogFilter(query: 'matrix'),
          sort: CatalogSort.title,
          limit: 100,
        );
        expect(all, isNotEmpty);
        final hidden = await db.queryMovies(
          sub,
          filter: CatalogFilter(
            query: 'matrix',
            hiddenContentIds: {all.first.id},
            hiddenCategories: const {'c2'},
            onlyIds: {for (final m in all) m.id},
          ),
          sort: CatalogSort.title,
          limit: 100,
        );
        expect(hidden.map((m) => m.id), isNot(contains(all.first.id)));
        expect(
          hidden.every((m) => m.categoryId != 'c2'),
          isTrue,
        );
      });
    }

    test('instr et LIKE donnent le même résultat, caractères spéciaux compris',
        () async {
      final special = [
        _movie('s1', '100% Pur_Sang', genre: 'Drame'),
        _movie('s2', r'Back\Slash', genre: 'Action'),
        _movie('s3', 'Étoile ÉTÉ', genre: 'Comédie'),
        _movie('s4', 'Plain', genre: 'a%b'),
        _movie('s5', 'Underscore', genre: 'x_y'),
      ];
      await db.replaceMovies(sub, 'special', special);
      db.memorySearchEnabled = false;
      addTearDown(() => CatalogDb.useInstrSearch = true);
      for (final query in const [
        '%',
        '_',
        r'\',
        'ÉTOILE',
        'été',
        'pur_s',
        'a%b',
        'x_y',
        '  plain ',
        'zzz',
      ]) {
        final q = query.trim().toLowerCase();
        final expected = [
          for (final m in special)
            if ('${m.title.toLowerCase()}\u0001${m.genre.toLowerCase()}'
                .contains(q))
              m.id,
        ]..sort();
        for (final instr in [true, false]) {
          CatalogDb.useInstrSearch = instr;
          final got = await db.queryMovies(
            sub,
            filter: CatalogFilter(query: query),
            sort: CatalogSort.title,
            limit: 100,
          );
          expect(got.map((m) => m.id).toList()..sort(), expected,
              reason: 'q="$query" instr=$instr',);
        }
      }
    });

    test('la copie en mémoire se recharge après une nouvelle génération',
        () async {
      await db.prepareSearch(kind: CatalogKind.vod, subKey: sub);
      expect(db.memoryIndexReady(CatalogKind.vod, sub), isTrue);
      await db.replaceMovies(sub, 'search2', [
        _movie('z1', 'Zorro Matrix', category: 'c9'),
      ]);
      // Périmée : la requête SQL répond le temps du rechargement.
      expect(db.memoryIndexReady(CatalogKind.vod, sub), isFalse);
      final during = await db.queryMovies(
        sub,
        filter: const CatalogFilter(query: 'matrix'),
      );
      expect(during.map((m) => m.id), ['z1']);
      await db.prepareSearch(kind: CatalogKind.vod, subKey: sub);
      expect(db.memoryIndexReady(CatalogKind.vod, sub), isTrue);
      final after = await db.queryMovies(
        sub,
        filter: const CatalogFilter(query: 'matrix'),
      );
      expect(after.map((m) => m.id), ['z1']);
    });

    test('plan : parcours de l’index étroit, sans balayer la table', () async {
      for (final sort in CatalogSort.values) {
        for (final category in const ['', 'c1']) {
          final plan = (await db.explainPage(
            CatalogKind.vod,
            sub,
            filter: CatalogFilter(categoryId: category, query: 'ma'),
            sort: sort,
            after: const CatalogCursor(
              id: 'm01',
              title: 'Matrix',
              added: 1700000000,
              rating: 5,
              year: 2000,
            ),
          ))
              .join(' | ');
          final reason = '${sort.name} cat=$category : $plan';
          expect(plan, contains('COVERING INDEX idx_items_search'),
              reason: reason,);
          expect(plan, isNot(contains('SCAN items')), reason: reason);
          // La table n'est lue que par clé primaire (jamais en parcourant un
          // index de tri, ce que faisait le SQLite de la TV sans CROSS JOIN).
          for (final scanned in const [
            'idx_items_added_full',
            'idx_items_cat_added',
            'idx_items_title',
            'idx_items_cat_title',
            'idx_items_source_order',
          ]) {
            expect(plan, isNot(contains(scanned)), reason: reason);
          }
          expect(plan, contains('USING PRIMARY KEY'), reason: reason);
        }
      }
    });

    Future<bool> indexExists() async {
      final raw = await databaseFactory.openDatabase(
        '${dir.path}\\t.db',
        options: OpenDatabaseOptions(singleInstance: false, readOnly: true),
      );
      try {
        return (await raw.rawQuery(
          "SELECT 1 FROM sqlite_master WHERE name = 'idx_items_search'",
        ))
            .isNotEmpty;
      } finally {
        await raw.close();
      }
    }

    test('l’index est créé à la première recherche seulement', () async {
      await db.queryMovies(sub);
      expect(await indexExists(), isFalse);
      await db.queryMovies(sub, filter: const CatalogFilter(query: 'ma'));
      expect(await indexExists(), isTrue);
    });

    test('prepareSearch crée l’index avant toute requête', () async {
      expect(await indexExists(), isFalse);
      await db.prepareSearch();
      expect(await indexExists(), isTrue);
    });
  });

  test('champs de lecture conservés', () async {
    final m = (await db.queryMovies(sub, sort: CatalogSort.title)).first;
    expect(m.streamId, 's1');
    expect(m.containerExtension, 'mkv');
    expect(m.posterUrl, 'p1');
  });

  test('la pagination conserve un ordre stable pour les titres identiques',
      () async {
    await db.replaceMovies(sub, 'duplicates', [
      _movie('3', 'Identique'),
      _movie('1', 'Identique'),
      _movie('2', 'Identique'),
    ]);
    for (final sort in CatalogSort.values) {
      final ids = <String>[];
      for (var offset = 0; offset < 3; offset++) {
        final page =
            await db.queryMovies(sub, sort: sort, limit: 1, offset: offset);
        ids.add(page.single.id);
      }
      expect(ids, ['1', '2', '3'], reason: sort.name);
    }
  });

  test('compteurs par catégorie et remplacement', () async {
    expect(
      await db.categoryCounts(CatalogKind.vod, sub),
      {'c1': 2, 'c2': 1},
    );
    await db.replaceMovies(sub, 'sig2', [_movie('9', 'Zulu')]);
    expect(await db.count(CatalogKind.vod, sub), 1);
    expect(await db.isCurrent(CatalogKind.vod, sub, 'sig2'), isTrue);
  });

  test('les lectures voient le catalogue publié pendant les lots', () async {
    final firstBatch = Completer<void>();
    final resume = Completer<void>();
    var batches = 0;
    final staged = CatalogDb.forTesting(
      '${dir.path}\\concurrent.db',
      afterBatchForTesting: () async {
        batches++;
        if (batches == 2) {
          firstBatch.complete();
          await resume.future;
        }
      },
    );
    await staged.replaceMovies(sub, 'old', [_movie('old', 'Ancien')]);
    final replacement = staged.replaceMovies(
      sub,
      'new',
      List.generate(501, (i) => _movie('$i', 'Film $i')),
    );
    await firstBatch.future;
    expect(await staged.count(CatalogKind.vod, sub), 1);
    expect((await staged.queryMovies(sub)).single.id, 'old');
    expect(await staged.isCurrent(CatalogKind.vod, sub, 'old'), isTrue);
    resume.complete();
    await replacement;
    expect(await staged.count(CatalogKind.vod, sub), 501);
    expect(await staged.isCurrent(CatalogKind.vod, sub, 'new'), isTrue);
  });

  test('une insertion échouée conserve le catalogue publié', () async {
    var calls = 0;
    final staged = CatalogDb.forTesting(
      '${dir.path}\\failed.db',
      afterBatchForTesting: () async {
        calls++;
        if (calls == 2) throw StateError('interruption simulée');
      },
    );
    await staged.replaceMovies(sub, 'old', [_movie('old', 'Ancien')]);
    await staged.replaceMovies(sub, 'new', [_movie('new', 'Nouveau')]);
    expect(await staged.isCurrent(CatalogKind.vod, sub, 'old'), isTrue);
    expect((await staged.queryMovies(sub)).single.id, 'old');
  });

  test('active WAL et indexe le tri par titre', () async {
    final opened = await databaseFactory.openDatabase('${dir.path}\\t.db');
    final journal = await opened.rawQuery('PRAGMA journal_mode');
    expect(journal.single.values.single.toString().toLowerCase(), 'wal');
    final plan = await opened.rawQuery(
      'EXPLAIN QUERY PLAN SELECT id FROM items '
      'WHERE kind = ? AND sub_key = ? ORDER BY title_key LIMIT ?',
      [CatalogKind.vod.index, 'key', 72],
    );
    expect(
        plan.map((row) => row['detail']).join(), contains('idx_items_title'),);
  });

  test('suppression après remplacement retire le catalogue actif', () async {
    await db.replaceMovies(sub, 'sig2', [_movie('9', 'Zulu')]);
    await db.clear(kind: CatalogKind.vod, subKey: sub);
    expect(await db.hasData(CatalogKind.vod, sub), isFalse);
    expect(await db.queryMovies(sub), isEmpty);
  });

  test('une génération sans métadonnées publiées reste invisible', () async {
    final raw = await databaseFactory.openDatabase('${dir.path}\\t.db');
    await raw.rawInsert(
      'INSERT INTO items (kind, sub_key, id, title, title_key, search_key, '
      'poster, year, genre, rating, category_id, pegi, added, stream_id, ext, sort_added) '
      'SELECT kind, ?, id, title, title_key, search_key, '
      'poster, year, genre, rating, category_id, pegi, added, stream_id, ext, sort_added '
      'FROM items WHERE kind = ? AND sub_key = '
      '(SELECT data_key FROM meta WHERE kind = ? AND sub_key = ?)',
      ['abandoned', CatalogKind.vod.index, CatalogKind.vod.index, sub],
    );
    expect(await db.queryMovies('abandoned'), isEmpty);
    expect(await db.count(CatalogKind.vod, 'abandoned'), 0);
  });

  test('reprend le nettoyage des générations abandonnées au redémarrage',
      () async {
    final path = '${dir.path}\\t.db';
    final raw = await databaseFactory.openDatabase(path);
    for (final key in ['interrupted-stage', 'previous-generation']) {
      await raw.rawInsert(
        'INSERT INTO items (kind, sub_key, id, title, title_key, search_key, '
        'poster, year, genre, rating, category_id, pegi, added, stream_id, ext, sort_added) '
        'SELECT kind, ?, id, title, title_key, search_key, '
        'poster, year, genre, rating, category_id, pegi, added, stream_id, ext, sort_added '
        'FROM items WHERE kind = ? AND sub_key = '
        '(SELECT data_key FROM meta WHERE kind = ? AND sub_key = ?)',
        [key, CatalogKind.vod.index, CatalogKind.vod.index, sub],
      );
      await raw.insert('pending_cleanup', {
        'kind': CatalogKind.vod.index,
        'data_key': key,
      });
    }

    final reopened = CatalogDb.forTesting(path);
    expect(await reopened.hasData(CatalogKind.vod, sub), isTrue);
    // Le nettoyage est placé dans la file avant cette suppression sans effet.
    await reopened.clear(kind: CatalogKind.series, subKey: sub);
    expect(await reopened.count(CatalogKind.vod, sub), 3);
    expect(await raw.query('pending_cleanup'), isEmpty);
    final rows = await raw.rawQuery(
      'SELECT COUNT(*) AS n FROM items WHERE sub_key IN (?, ?)',
      ['interrupted-stage', 'previous-generation'],
    );
    expect(rows.single['n'], 0);
  });

  test('recrée la base quand trop de générations ont été abandonnées',
      () async {
    final path = '${dir.path}\\t.db';
    final raw = await databaseFactory.openDatabase(path);
    for (var i = 0; i < 3; i++) {
      await raw.insert('pending_cleanup', {
        'kind': CatalogKind.vod.index,
        'data_key': 'interrupted-$i',
      });
    }
    await raw.close();

    final reopened = CatalogDb.forTesting(path);
    expect(await reopened.hasData(CatalogKind.vod, sub), isFalse);
    expect(await reopened.count(CatalogKind.vod, sub), 0);
    await reopened.replaceMovies(sub, 'again', [_movie('9', 'Zulu')]);
    expect(await reopened.count(CatalogKind.vod, sub), 1);
  });

  test('recrée la base au-delà du plafond de taille', () async {
    final path = '${dir.path}\\t.db';
    final oversized = CatalogDb.forTesting(path, maxDatabaseBytes: 1);
    expect(await oversized.hasData(CatalogKind.vod, sub), isFalse);
    await oversized.closeForTesting();
  });

  test('une synchronisation identique déjà publiée n’est pas réécrite',
      () async {
    final before = CatalogDb.revision.value;
    await db.syncMovies(sub, 'sig1', [_movie('9', 'Zulu')]);
    expect(CatalogDb.revision.value, before);
    expect(await db.count(CatalogKind.vod, sub), 3);

    // Deux synchronisations identiques en file : la seconde ne réécrit rien.
    final first = db.syncMovies(sub, 'sig2', [_movie('8', 'Yankee')]);
    final second = db.syncMovies(sub, 'sig2', [_movie('8', 'Yankee')]);
    await Future.wait([first, second]);
    expect(CatalogDb.revision.value, before + 1);
    expect(await db.count(CatalogKind.vod, sub), 1);
  });

  test('le fichier ne gonfle pas après des remplacements successifs', () async {
    final rows = [
      for (var i = 0; i < 4000; i++)
        _movie('$i', 'Film numéro $i', description: 'x' * 200),
    ];
    await db.replaceMovies(sub, 'a', rows);
    final first = await db.sizeOnDisk();
    for (final signature in ['b', 'c', 'd']) {
      await db.replaceMovies(sub, signature, rows);
    }
    final after = await db.sizeOnDisk();
    expect(after, lessThan(first * 1.5));
  });

  test('reset supprime le catalogue et la base repart vide', () async {
    expect(await db.hasData(CatalogKind.vod, sub), isTrue);
    await db.reset();
    expect(await db.hasData(CatalogKind.vod, sub), isFalse);
    await db.replaceMovies(sub, 'again', [_movie('9', 'Zulu')]);
    expect(await db.count(CatalogKind.vod, sub), 1);
  });

  test('chaque lot écrit signale sa progression', () async {
    final before = CatalogDb.writeProgress.value;
    await db.replaceMovies(sub, 'progress', [_movie('9', 'Zulu')]);
    expect(CatalogDb.writeProgress.value, greaterThan(before));
  });

  test('remplacements et suppression concurrents sont sérialisés', () async {
    final paused = Completer<void>();
    final resume = Completer<void>();
    var batches = 0;
    final staged = CatalogDb.forTesting(
      '${dir.path}\\queue.db',
      afterBatchForTesting: () async {
        if (++batches == 1) {
          paused.complete();
          await resume.future;
        }
      },
    );
    final first = staged.replaceMovies(sub, 'first', [_movie('1', 'Premier')]);
    await paused.future;
    final second =
        staged.replaceMovies(sub, 'second', [_movie('2', 'Deuxième')]);
    final clear = staged.clear(kind: CatalogKind.vod, subKey: sub);
    resume.complete();
    await Future.wait([first, second, clear]);
    expect(await staged.hasData(CatalogKind.vod, sub), isFalse);
    final raw = await databaseFactory.openDatabase('${dir.path}\\queue.db');
    expect(await raw.query('items'), isEmpty);
    expect(await raw.query('pending_cleanup'), isEmpty);
  });

  test('migration préserve les catalogues version 1', () async {
    final path = '${dir.path}\\legacy.db';
    final legacy = await databaseFactory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE items (
              kind INTEGER NOT NULL, sub_key TEXT NOT NULL, id TEXT NOT NULL,
              title TEXT NOT NULL, title_key TEXT NOT NULL, search_key TEXT NOT NULL,
              poster TEXT NOT NULL, year INTEGER NOT NULL, genre TEXT NOT NULL,
              rating REAL NOT NULL, category_id TEXT NOT NULL, pegi TEXT,
              added INTEGER NOT NULL, stream_id TEXT NOT NULL DEFAULT '',
              ext TEXT NOT NULL DEFAULT '', PRIMARY KEY(kind, sub_key, id)
            ) WITHOUT ROWID
          ''');
          await db.execute('''
            CREATE TABLE meta (
              kind INTEGER NOT NULL, sub_key TEXT NOT NULL,
              signature TEXT NOT NULL, count INTEGER NOT NULL,
              updated_at INTEGER NOT NULL, PRIMARY KEY(kind, sub_key)
            )
          ''');
          await db.insert('items', {
            'kind': 0,
            'sub_key': sub,
            'id': 'legacy',
            'title': 'Ancien',
            'title_key': 'ancien',
            'search_key': 'ancien',
            'poster': '',
            'year': 0,
            'genre': '',
            'rating': 0,
            'category_id': '',
            'added': 1700000000,
          });
          await db.insert('meta', {
            'kind': 0,
            'sub_key': sub,
            'signature': 'old',
            'count': 1,
            'updated_at': 0,
          });
        },
      ),
    );
    await legacy.close();
    final migrated = CatalogDb.forTesting(path);
    expect(await migrated.hasClassifiedData(CatalogKind.vod, sub), isFalse);
    expect(await migrated.isCurrent(CatalogKind.vod, sub, 'old'), isFalse);
    final oldMovie = (await migrated.queryMovies(sub)).single;
    expect(oldMovie.id, 'legacy');
    expect(oldMovie.addedDate!.millisecondsSinceEpoch, 1700000000 * 1000);
    final rows = await databaseFactory
        .openDatabase(path)
        .then((db) => db.query('items', columns: ['sort_added']));
    expect(rows.single['sort_added'], 1700000000);
    await migrated.replaceMovies(sub, 'new', [_movie('new', 'Nouveau')]);
    expect((await migrated.queryMovies(sub)).single.id, 'new');
    expect(await migrated.hasClassifiedData(CatalogKind.vod, sub), isTrue);
  });

  test('signatureOf varie avec le contenu', () {
    final a = Uint8List.fromList(List.filled(10000, 1));
    final b = Uint8List.fromList([...List.filled(9999, 1), 2]);
    final middle = Uint8List.fromList(a)..[5000] = 2;
    expect(CatalogDb.signatureOf(a, 3), CatalogDb.signatureOf(a, 3));
    expect(CatalogDb.signatureOf(a, 3), isNot(CatalogDb.signatureOf(b, 3)));
    expect(
        CatalogDb.signatureOf(a, 3), isNot(CatalogDb.signatureOf(middle, 3)),);
    expect(CatalogDb.signatureOf(a, 3), isNot(CatalogDb.signatureOf(a, 4)));
  });

  test('middle-only changes refresh both VOD and series catalogues', () async {
    final oldBytes = Uint8List(9000);
    final newBytes = Uint8List.fromList(oldBytes)..[4500] = 1;
    final oldSignature = await CatalogDb.signatureInBackground(oldBytes, 1);
    final newSignature = await CatalogDb.signatureInBackground(newBytes, 1);
    expect(newSignature, isNot(oldSignature));

    await db.syncMovies(sub, oldSignature, [_movie('old', 'Ancien')]);
    await db.syncMovies(sub, newSignature, [_movie('new', 'Nouveau')]);
    expect((await db.queryMovies(sub)).single.id, 'new');

    await db.syncSeries(
      sub,
      oldSignature,
      [
        Series.fromMap({'series_id': 'old', 'name': 'Ancienne'}),
      ],
    );
    await db.syncSeries(
      sub,
      newSignature,
      [
        Series.fromMap({'series_id': 'new', 'name': 'Nouvelle'}),
      ],
    );
    expect((await db.querySeries(sub)).single.id, 'new');
  });

  test('series sorting uses modification dates without marking them as new',
      () async {
    final fallback = Series.fromMap({
      'series_id': 'modified',
      'name': 'Modification',
      'last_modified': '1730000000',
    });
    final added = Series.fromMap({
      'series_id': 'added',
      'name': 'Ajout',
      'added': '1720000000',
      'last_modified': '1740000000',
    });
    await db.replaceSeries(sub, 'dates', [added, fallback]);
    final first = await db.querySeries(sub, limit: 1);
    expect(first.single.id, 'modified');
    expect(first.single.addedDate, isNull);
    expect(first.single.isNew, isFalse);
    final next = await db.querySeries(
      sub,
      limit: 1,
      after: CatalogCursor.fromSeries(first.single),
    );
    expect(next.single.id, 'added');
    expect(next.single.catalogSortDate!.millisecondsSinceEpoch,
        added.addedDate!.millisecondsSinceEpoch,);
  });
}
