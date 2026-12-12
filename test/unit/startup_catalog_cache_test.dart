import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_3d_flutter/core/services/startup_refresh_controller.dart';
import 'package:orbit_3d_flutter/models/channel.dart';
import 'package:orbit_3d_flutter/models/movie.dart';
import 'package:orbit_3d_flutter/models/series.dart';
import 'package:orbit_3d_flutter/services/api_service.dart';
import 'package:orbit_3d_flutter/services/catalog_db.dart';
import 'package:orbit_3d_flutter/services/catalog_disk_cache.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _Api extends ApiService {
  @override
  Future<String?> resolveSubscriptionCacheKey() async => 'panel|user';

  @override
  Future<void> waitForCatalogSyncs() async {}
}

class _BlockingApi extends _Api {
  final firstSync = Completer<void>();
  final entered = Completer<void>();
  final events = <String>[];
  int syncCount = 0;

  @override
  Future<void> waitForCatalogSyncs() async {
    events.add('sync${++syncCount}');
    if (syncCount == 1) {
      entered.complete();
      await firstSync.future;
    }
  }
}

class _StreamingCache extends CatalogDiskCache {
  _StreamingCache(super.directoryPath) : super.forTesting();

  @override
  Future<Uint8List?> read(
    String name,
    String subscriptionKey, {
    Duration maxAgeLimit = CatalogDiskCache.maxAge,
  }) =>
      throw StateError('startup must not read the entire cache');
}

Movie _movie(String id) => Movie(
      id: id,
      title: id,
      description: 'description',
      posterUrl: '',
      year: 2020,
      genre: '',
      director: '',
      rating: 0,
      pegi: '',
      streamId: id,
    );

Series _series(String id) => Series(
      id: id,
      title: id,
      description: 'description',
      coverUrl: '',
      year: 2020,
      genre: '',
      director: '',
      rating: 0,
      pegi: '',
      episodes: const [],
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  test(
      'streamed cache digest matches the complete file and rejects stale files',
      () async {
    final dir = await Directory.systemTemp.createTemp('startup_digest_');
    addTearDown(() => dir.delete(recursive: true));
    final cache = _StreamingCache(dir.path);
    final bytes = Uint8List.fromList(List.generate(200000, (i) => i % 251));
    await cache.write('vod', 'panel|user', bytes);
    expect(await cache.freshSha256('vod', 'panel|user'),
        sha256.convert(bytes).toString(),);
    final file = File('${dir.path}\\${cache.fileNameFor('vod', 'panel|user')}');
    await file
        .setLastModified(DateTime.now().subtract(const Duration(hours: 7)));
    expect(await cache.freshSha256('vod', 'panel|user'), isNull);
    await file.writeAsBytes([]);
    expect(await cache.freshSha256('vod', 'panel|user'), isNull);
  });

  test('startup waits for movie storage before loading series', () async {
    final dir = await Directory.systemTemp.createTemp('startup_serial_');
    addTearDown(() => dir.delete(recursive: true));
    final api = _BlockingApi();
    final controller = StartupRefreshController(
      api,
      steps: {StartupStep.movies, StartupStep.series},
      catalogCache: CatalogDiskCache.forTesting(dir.path),
      loadLiveChannels: () async => <Channel>[],
      loadMovies: () async {
        api.events.add('movies');
        return [_movie('movie')];
      },
      loadSeries: () async {
        api.events.add('series');
        return [_series('series')];
      },
      loadRadioChannels: () async => <Channel>[],
    );
    addTearDown(controller.dispose);
    final startup = controller.start();
    await api.entered.future;
    expect(api.events, ['movies', 'sync1']);
    api.firstSync.complete();
    await startup;
    expect(api.events, ['movies', 'sync1', 'series', 'sync2']);
  });

  for (final kind in CatalogKind.values) {
    for (final scenario in ['matching', 'changed', 'duplicate', 'stale']) {
      test('startup uses only a complete fresh index: $kind $scenario',
          () async {
        final dir = await Directory.systemTemp.createTemp('startup_catalog_');
        final dbPath = '${dir.path}\\catalog.db';
        addTearDown(() async {
          await (await databaseFactory.openDatabase(dbPath)).close();
          await dir.delete(recursive: true);
        });
        final cache = CatalogDiskCache.forTesting(dir.path);
        final db = CatalogDb.forTesting(dbPath);
        const key = 'panel|user';
        final bytes =
            Uint8List.fromList(utf8.encode('[{"id":"a"},{"id":"b"}]'));
        final source = scenario == 'changed'
            ? Uint8List.fromList(utf8.encode('[{"id":"a"},{"id":"c"}]'))
            : bytes;
        final movies = scenario == 'duplicate'
            ? [_movie('a'), _movie('a')]
            : [_movie('a'), _movie('b')];
        final series = scenario == 'duplicate'
            ? [_series('a'), _series('a')]
            : [_series('a'), _series('b')];
        final name = kind == CatalogKind.vod ? 'vod' : 'series';
        final signature = CatalogDb.signatureOf(bytes, 2);
        if (kind == CatalogKind.vod) {
          await db.replaceMovies(key, signature, movies);
        } else {
          await db.replaceSeries(key, signature, series);
        }
        await cache.write(name, key, source);
        if (scenario == 'stale') {
          await File('${dir.path}\\${cache.fileNameFor(name, key)}')
              .setLastModified(
                  DateTime.now().subtract(const Duration(hours: 7)),);
        }
        var loads = 0;
        final loaded = Completer<void>();
        final controller = StartupRefreshController(
          _Api(),
          steps: {
            kind == CatalogKind.vod ? StartupStep.movies : StartupStep.series,
          },
          catalogCache: cache,
          catalogDb: db,
          loadLiveChannels: () async => <Channel>[],
          loadMovies: () async {
            loads++;
            loaded.complete();
            return movies;
          },
          loadSeries: () async {
            loads++;
            loaded.complete();
            return series;
          },
          loadRadioChannels: () async => <Channel>[],
        );
        addTearDown(controller.dispose);
        await controller.start();
        expect(controller.hasCatalogData, isTrue);
        if (scenario == 'matching') {
          await Future<void>.delayed(const Duration(milliseconds: 3500));
          expect(loads, 0);
        } else {
          await loaded.future.timeout(const Duration(seconds: 8));
          expect(loads, 1);
        }
      });
    }
  }
}
