import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_3d_flutter/models/channel.dart';
import 'package:orbit_3d_flutter/models/m3u_playlist.dart';
import 'package:orbit_3d_flutter/models/movie.dart';
import 'package:orbit_3d_flutter/models/series.dart';
import 'package:orbit_3d_flutter/models/subscription.dart';
import 'package:orbit_3d_flutter/providers/catalog_providers.dart' as split;
import 'package:orbit_3d_flutter/providers/catalog_db_provider.dart';
import 'package:orbit_3d_flutter/providers/category_change_provider.dart';
import 'package:orbit_3d_flutter/providers/content_filter_provider.dart';
import 'package:orbit_3d_flutter/providers/providers.dart' as public;
import 'package:orbit_3d_flutter/providers/vod_category_filter_provider.dart';
import 'package:orbit_3d_flutter/services/api_service.dart';
import 'package:orbit_3d_flutter/services/catalog_db.dart';
import 'package:orbit_3d_flutter/services/catalog_disk_cache.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _Filter extends VodCategoryFilterNotifier {
  @override
  VodCategoryFilter build() => const VodCategoryFilter(
        subscriptionId: 'test',
        hiddenLiveCategoryIds: {'hidden'},
        hiddenVodCategoryIds: {'hidden'},
        hiddenSeriesCategoryIds: {'hidden'},
      );
}

class _Api extends ApiService {
  _Api(this.playlist);
  final M3uPlaylist playlist;
  int requests = 0;
  final movies = <Movie>[];
  final series = <Series>[];

  @override
  Future<M3uPlaylist> fetchM3uPlaylist(String url,
      {void Function()? onParsing,}) async {
    requests++;
    return playlist;
  }

  @override
  Future<List<Movie>> fetchMovies() async => movies;

  @override
  Future<List<Series>> fetchSeries() async => series;

  @override
  Future<String?> resolveSubscriptionCacheKey() async => null;

  @override
  Future<void> waitForCatalogSyncs() async {}
}

class _IndexedApi extends _Api {
  _IndexedApi(super.playlist);
  int movieCalls = 0;
  int seriesCalls = 0;

  @override
  Future<String?> resolveSubscriptionCacheKey() async => 'key';
  @override
  Future<void> waitForCatalogSyncs() async {}
  @override
  Future<List<Movie>> fetchMovies() async {
    movieCalls++;
    return movies;
  }

  @override
  Future<List<Series>> fetchSeries() async {
    seriesCalls++;
    return series;
  }
}

class _PendingPlaylistApi extends ApiService {
  final callbacks = <void Function()>[];
  final requests = <Completer<M3uPlaylist>>[];

  @override
  Future<M3uPlaylist> fetchM3uPlaylist(String url,
      {void Function()? onParsing,}) {
    callbacks.add(onParsing!);
    final request = Completer<M3uPlaylist>();
    requests.add(request);
    return request.future;
  }
}

class _PendingLiveApi extends ApiService {
  final requests = <Completer<List<Channel>>>[];

  @override
  Future<List<Channel>> fetchLiveChannels() {
    final request = Completer<List<Channel>>();
    requests.add(request);
    return request.future;
  }
}

class _WaitingCategoryCountTracker extends CategoryCountTracker {
  _WaitingCategoryCountTracker(super.databasePath) : super.forTesting();

  int _pending = 0;
  Completer<void> _idle = Completer<void>()..complete();

  Future<void> waitForWrites() => _idle.future;

  @override
  Future<void> record(
    CategoryChangeKey key,
    Iterable<CatalogItemIdentity> items, {
    required bool refresh,
  }) async {
    if (_pending++ == 0) _idle = Completer<void>();
    try {
      await super.record(key, items, refresh: refresh);
    } finally {
      if (--_pending == 0) _idle.complete();
    }
  }
}

class _BlockingCategoryCountTracker extends CategoryCountTracker {
  _BlockingCategoryCountTracker(this.release);

  final Completer<void> release;
  final Completer<void> started = Completer<void>();
  final Completer<void> finished = Completer<void>();
  int calls = 0;
  int _completed = 0;

  @override
  Future<void> record(
    CategoryChangeKey key,
    Iterable<CatalogItemIdentity> items, {
    required bool refresh,
  }) async {
    calls++;
    if (!started.isCompleted) started.complete();
    await release.future;
    if (++_completed == 2) finished.complete();
  }
}

Channel _channel(String id, String category) => Channel(
      id: id,
      name: id,
      logoUrl: '',
      streamUrl: '',
      group: category,
      categoryId: category,
    );

Movie _movie(String id, String category) => Movie(
      id: id,
      title: id,
      description: '',
      posterUrl: '',
      year: 0,
      genre: '',
      director: '',
      rating: 0,
      pegi: '',
      streamId: id,
      categoryId: category,
    );

Series _series(String id, String category) => Series(
      id: id,
      title: id,
      description: '',
      coverUrl: '',
      year: 0,
      genre: '',
      director: '',
      rating: 0,
      pegi: '',
      episodes: const [],
      categoryId: category,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Directory dir;
  late _WaitingCategoryCountTracker tracker;
  late List<CatalogDb> databases;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    dir = await Directory.systemTemp.createTemp('catalog_providers_test_');
    databases = [];
    tracker = _WaitingCategoryCountTracker(
      '${dir.path}${Platform.pathSeparator}changes.db',
    );
  });
  tearDown(() async {
    await tracker.close();
    for (final db in databases) {
      await db.closeForTesting();
    }
    await dir.delete(recursive: true);
  });

  test('live future completes when the active subscription is revalidated',
      () async {
    final api = _PendingLiveApi();
    final sub = Subscription(
      id: 'xtream',
      name: 'Xtream',
      type: SubscriptionType.xtream,
      createdAt: DateTime(2020),
    );
    final active = StateProvider<Subscription>((ref) => sub);
    final container = ProviderContainer(overrides: [
      public.apiServiceProvider.overrideWithValue(api),
      public.activeSubscriptionProvider
          .overrideWith((ref) => ref.watch(active)),
    ],);
    addTearDown(container.dispose);
    final subscription = container.listen(
      public.liveChannelsProvider,
      (previous, next) {},
    );
    addTearDown(subscription.close);
    final loading = container.read(public.liveChannelsProvider.future);
    expect(api.requests, hasLength(1));
    container.read(active.notifier).state =
        sub.copyWith(validUntil: DateTime(2030));
    await container.pump();
    expect(api.requests, hasLength(2));
    for (final request in api.requests) {
      request.complete([_channel('live', 'category')]);
    }
    final result = await loading.timeout(const Duration(seconds: 2));
    expect(result.single.id, 'live');
  });

  test('invalidated playlist cannot emit a stale parsing milestone', () async {
    final api = _PendingPlaylistApi();
    final container = ProviderContainer(overrides: [
      public.apiServiceProvider.overrideWithValue(api),
      public.activeSubscriptionProvider.overrideWithValue(Subscription(
        id: 'm3u',
        name: 'M3U',
        type: SubscriptionType.m3u,
        m3uUrl: 'https://example.test/playlist',
        createdAt: DateTime(2020),
      ),),
    ],);
    addTearDown(container.dispose);
    var milestones = 0;
    final events = container
        .read(split.m3uParsingEventsProvider)
        .stream
        .listen((_) => milestones++);
    addTearDown(events.cancel);
    final listener = container.listen(split.m3uPlaylistProvider, (_, __) {});
    addTearDown(listener.close);
    expect(api.requests, hasLength(1));
    container.invalidate(split.m3uPlaylistProvider);
    await container.pump();
    expect(api.requests, hasLength(2));
    api.callbacks.first();
    expect(milestones, 0);
    api.callbacks.last();
    expect(milestones, 1);
    for (final request in api.requests) {
      request.complete(
        const M3uPlaylist(channels: [], radios: [], movies: [], series: []),
      );
    }
    await container.pump();
  });

  test('catalog facade exports the original provider identities', () {
    expect(public.m3uPlaylistProvider, same(split.m3uPlaylistProvider));
    expect(public.liveChannelsAllProvider, same(split.liveChannelsAllProvider));
    expect(public.liveChannelsProvider, same(split.liveChannelsProvider));
    expect(public.moviesProvider, same(split.moviesProvider));
    expect(public.seriesProvider, same(split.seriesProvider));
    expect(public.seriesInfoProvider, same(split.seriesInfoProvider));
    expect(public.radioChannelsProvider, same(split.radioChannelsProvider));
    expect(public.moviesCompactProvider, same(split.moviesCompactProvider));
    expect(public.seriesCompactProvider, same(split.seriesCompactProvider));
    expect(public.vodCategoriesProvider, same(split.vodCategoriesProvider));
    expect(
        public.seriesCategoriesProvider, same(split.seriesCategoriesProvider),);
    expect(public.liveCategoriesFromM3UProvider,
        same(split.liveCategoriesFromM3UProvider),);
  });

  test('compact projections stay cached briefly after the last screen leaves', () async {
    final container = ProviderContainer(overrides: [
      contentFilterProvider.overrideWithValue(const ContentFilter.none()),
      vodCategoryFilterProvider.overrideWith(_Filter.new),
      catalogDbKeyProvider(CatalogKind.vod).overrideWith((ref) async => null),
      catalogDbKeyProvider(CatalogKind.series)
          .overrideWith((ref) async => null),
      split.moviesProvider.overrideWith((ref) async => [_movie('m', 'c')]),
      split.seriesProvider.overrideWith((ref) async => [_series('s', 'c')]),
    ],);
    addTearDown(container.dispose);
    final movies = container.listen(split.moviesCompactProvider, (_, __) {});
    final series = container.listen(split.seriesCompactProvider, (_, __) {});
    expect(
        await container.read(split.moviesCompactProvider.future), hasLength(1),);
    expect(
        await container.read(split.seriesCompactProvider.future), hasLength(1),);
    movies.close();
    series.close();
    await container.pump();
    expect(container.exists(split.moviesCompactProvider), isTrue);
    expect(container.exists(split.seriesCompactProvider), isTrue);
  });

  test('favorites are read by id without loading the whole catalog', () async {
    final db = CatalogDb.forTesting(
      '${dir.path}${Platform.pathSeparator}by_ids.db',
    );
    databases.add(db);
    final bytes = Uint8List.fromList([1, 2, 3]);
    final movies = [
      for (var i = 0; i < 50; i++) _movie('m$i', 'shown'),
      _movie('secret', 'hidden'),
    ];
    final series = [_series('show', 'shown'), _series('secret', 'hidden')];
    await db.replaceMovies(
        'key', CatalogDb.signatureOf(bytes, movies.length), movies,);
    await db.replaceSeries(
        'key', CatalogDb.signatureOf(bytes, series.length), series,);
    final container = ProviderContainer(overrides: [
      contentFilterProvider.overrideWithValue(const ContentFilter.none()),
      vodCategoryFilterProvider.overrideWith(_Filter.new),
      catalogDatabaseProvider.overrideWithValue(db),
      catalogDbKeyProvider(CatalogKind.vod).overrideWith((ref) async => 'key'),
      catalogDbKeyProvider(CatalogKind.series)
          .overrideWith((ref) async => 'key'),
      // La lecture complète du catalogue prend plusieurs minutes sur la TV :
      // la page Favoris ne doit pas la déclencher.
      split.moviesCompactProvider
          .overrideWith((ref) => throw StateError('full films loaded')),
      split.seriesCompactProvider
          .overrideWith((ref) => throw StateError('full series loaded')),
      split.moviesProvider
          .overrideWith((ref) => throw StateError('full films loaded')),
      split.seriesProvider
          .overrideWith((ref) => throw StateError('full series loaded')),
    ],);
    addTearDown(container.dispose);

    final favoriteMovies = await container.read(
      split.moviesByIdsProvider(
        split.catalogIdsKey(['m3', 'm7', 'secret', 'absent']),
      ).future,
    );
    // Catégorie masquée et identifiant inconnu : absents, comme avec le
    // catalogue compact.
    expect(favoriteMovies.keys.toSet(), {'m3', 'm7'});
    expect(favoriteMovies['m3']!.categoryId, 'shown');

    final favoriteSeries = await container.read(
      split.seriesByIdsProvider(split.catalogIdsKey(['show', 'secret'])).future,
    );
    expect(favoriteSeries.keys, ['show']);

    expect(
      await container.read(split.moviesByIdsProvider('').future),
      isEmpty,
    );
  });

  test('compact providers read classified SQLite without loading full lists',
      () async {
    final db = CatalogDb.forTesting(
      '${dir.path}${Platform.pathSeparator}compact.db',
    );
    databases.add(db);
    final bytes = Uint8List.fromList([1, 2, 3]);
    final movies = [
      _movie('visible', 'shown'),
      _movie('hidden', 'hidden'),
      _movie('violent', 'shown').copyWith(description: 'gore'),
    ];
    final series = [_series('show', 'shown'), _series('secret', 'hidden')];
    await db.replaceMovies(
        'key', CatalogDb.signatureOf(bytes, movies.length), movies,);
    await db.replaceSeries(
        'key', CatalogDb.signatureOf(bytes, series.length), series,);
    final container = ProviderContainer(overrides: [
      contentFilterProvider.overrideWithValue(ContentFilter(
        hiddenContentIds: const {},
        hideAdultContent: false,
        hideViolentContent: true,
      ),),
      vodCategoryFilterProvider.overrideWith(_Filter.new),
      catalogDatabaseProvider.overrideWithValue(db),
      catalogDbKeyProvider(CatalogKind.vod).overrideWith((ref) async => 'key'),
      catalogDbKeyProvider(CatalogKind.series)
          .overrideWith((ref) async => 'key'),
      split.moviesProvider
          .overrideWith((ref) => throw StateError('full films loaded')),
      split.seriesProvider
          .overrideWith((ref) => throw StateError('full series loaded')),
    ],);
    addTearDown(container.dispose);
    final movieSubscription =
        container.listen(split.moviesCompactProvider, (_, __) {});
    final seriesSubscription =
        container.listen(split.seriesCompactProvider, (_, __) {});
    addTearDown(movieSubscription.close);
    addTearDown(seriesSubscription.close);
    expect(
      (await container.read(split.moviesCompactProvider.future))
          .map((m) => m.id),
      ['visible'],
    );
    expect(
      (await container.read(split.seriesCompactProvider.future))
          .map((s) => s.id),
      ['show'],
    );
  });

  test('M3U shares one playlist, preserves filters, categories and projections',
      () async {
    final visible = _series('visible-series', 'Visible');
    final playlist = M3uPlaylist(
      channels: [_channel('a', 'Visible'), _channel('b', 'hidden')],
      radios: [_channel('radio', 'Radio')],
      movies: [
        _movie('movie', 'Visible'),
        _movie('other', 'Visible'),
        _movie('hidden-movie', 'hidden'),
      ],
      series: [visible, _series('other-series', 'hidden')],
    );
    final api = _Api(playlist);
    final container = ProviderContainer(
      overrides: [
        categoryCountTrackerProvider.overrideWithValue(tracker),
        public.apiServiceProvider.overrideWithValue(api),
        catalogDbKeyProvider(CatalogKind.vod).overrideWith((ref) async => null),
        catalogDbKeyProvider(CatalogKind.series)
            .overrideWith((ref) async => null),
        public.activeSubscriptionProvider.overrideWithValue(
          Subscription(
            id: 'm3u',
            name: 'M3U',
            type: SubscriptionType.m3u,
            m3uUrl: 'https://example.test/playlist',
            createdAt: DateTime(2020),
          ),
        ),
        vodCategoryFilterProvider.overrideWith(_Filter.new),
      ],
    );
    addTearDown(container.dispose);
    expect((await container.read(public.liveChannelsAllProvider.future)).length,
        2,);
    expect(
      (await container.read(public.liveChannelsProvider.future))
          .map((c) => c.id),
      ['a'],
    );
    expect(
        (await container.read(public.radioChannelsProvider.future)).single.id,
        'radio',);
    expect(
      (await container.read(public.vodCategoriesProvider.future))
          .map((category) => (category.id, category.count)),
      [('Visible', 2), ('hidden', 1)],
    );
    expect(
      (await container.read(public.seriesCategoriesProvider.future))
          .map((category) => category.id),
      ['Visible', 'hidden'],
    );
    await container.read(public.moviesProvider.future);
    await container.read(public.seriesProvider.future);
    await tracker.waitForWrites();
    expect(
      (await container.read(public.moviesCompactProvider.future))
          .map((m) => m.id),
      ['movie', 'other'],
    );
    expect(
      (await container.read(public.seriesCompactProvider.future))
          .map((s) => s.id),
      ['visible-series'],
    );
    final detail =
        container.listen(public.seriesInfoProvider(visible.id), (_, __) {});
    addTearDown(detail.close);
    expect(await container.read(public.seriesInfoProvider(visible.id).future),
        same(visible),);
    expect(api.requests, 1);
  });

  test('Xtream filters hidden film and series categories before projection',
      () async {
    final api = _Api(const M3uPlaylist(
      channels: [],
      radios: [],
      movies: [],
      series: [],
    ),)
      ..movies.addAll(
          [_movie('shown-movie', 'shown'), _movie('hidden-movie', 'hidden')],)
      ..series.addAll([
        _series('shown-series', 'shown'),
        _series('hidden-series', 'hidden'),
      ]);
    final container = ProviderContainer(
      overrides: [
        categoryCountTrackerProvider.overrideWithValue(tracker),
        public.apiServiceProvider.overrideWithValue(api),
        catalogDbKeyProvider(CatalogKind.vod).overrideWith((ref) async => null),
        catalogDbKeyProvider(CatalogKind.series)
            .overrideWith((ref) async => null),
        public.activeSubscriptionProvider.overrideWithValue(
          Subscription(
            id: 'xtream',
            name: 'Xtream',
            type: SubscriptionType.xtream,
            createdAt: DateTime(2020),
          ),
        ),
        vodCategoryFilterProvider.overrideWith(_Filter.new),
      ],
    );
    addTearDown(container.dispose);
    final movies = await container.read(public.moviesProvider.future);
    final series = await container.read(public.seriesProvider.future);
    await tracker.waitForWrites();
    expect(movies.map((movie) => movie.id), ['shown-movie']);
    expect(series.map((item) => item.id), ['shown-series']);
    expect(
      (await container.read(public.moviesCompactProvider.future))
          .map((m) => m.id),
      ['shown-movie'],
    );
    expect(
      (await container.read(public.seriesCompactProvider.future))
          .map((s) => s.id),
      ['shown-series'],
    );
    expect(api.requests, 0);

    api.movies.add(_movie('new-movie', 'shown'));
    api.series.add(_series('new-series', 'shown'));
    ApiService.bypassCatalogCache = true;
    addTearDown(() => ApiService.bypassCatalogCache = false);
    container.invalidate(public.moviesProvider);
    container.invalidate(public.seriesProvider);
    await container.read(public.moviesProvider.future);
    await container.read(public.seriesProvider.future);
    await tracker.waitForWrites();
    expect(
      (await container.read(categoryIncreasesProvider((
        subscriptionId: 'xtream',
        catalog: CategoryCatalog.movies,
      ),).future,))
          .categories,
      {'shown': (total: 2, added: 1)},
    );
    expect(
      (await container.read(categoryIncreasesProvider((
        subscriptionId: 'xtream',
        catalog: CategoryCatalog.series,
      ),).future,))
          .categories,
      {'shown': (total: 2, added: 1)},
    );
  });

  test('Xtream combines hidden categories and parental classification',
      () async {
    final api = _Api(const M3uPlaylist(
      channels: [],
      radios: [],
      movies: [],
      series: [],
    ),)
      ..movies.addAll([
        _movie('visible', 'shown'),
        _movie('masked', 'hidden'),
        _movie('violent', 'shown').copyWith(description: 'Scène de violence'),
      ])
      ..series.addAll([
        _series('visible-series', 'shown'),
        _series('masked-series', 'hidden'),
        Series(
          id: 'violent-series',
          title: 'Série',
          description: 'Scène de violence',
          coverUrl: '',
          year: 0,
          genre: '',
          director: '',
          rating: 0,
          pegi: '',
          episodes: const [],
          categoryId: 'shown',
        ),
      ]);
    final container = ProviderContainer(overrides: [
      categoryCountTrackerProvider.overrideWithValue(tracker),
      public.apiServiceProvider.overrideWithValue(api),
      public.activeSubscriptionProvider.overrideWithValue(Subscription(
        id: 'xtream',
        name: 'Xtream',
        type: SubscriptionType.xtream,
        createdAt: DateTime(2020),
      ),),
      public.contentFilterProvider.overrideWith((ref) => public.ContentFilter(
            hiddenContentIds: const {},
            hideAdultContent: false,
            hideViolentContent: true,
          ),),
      vodCategoryFilterProvider.overrideWith(_Filter.new),
    ],);
    addTearDown(container.dispose);
    final movies = await container.read(public.moviesProvider.future);
    final series = await container.read(public.seriesProvider.future);
    await tracker.waitForWrites();
    expect(movies.map((movie) => movie.id), ['visible']);
    expect(series.map((item) => item.id), ['visible-series']);
  });

  test('catalog providers do not wait for novelty database writes', () async {
    final release = Completer<void>();
    final slowTracker = _BlockingCategoryCountTracker(release);
    final api = _Api(const M3uPlaylist(
      channels: [],
      radios: [],
      movies: [],
      series: [],
    ),)
      ..movies.add(_movie('movie', 'shown'))
      ..series.add(_series('series', 'shown'));
    final container = ProviderContainer(
      overrides: [
        categoryCountTrackerProvider.overrideWithValue(slowTracker),
        public.apiServiceProvider.overrideWithValue(api),
        public.activeSubscriptionProvider.overrideWithValue(
          Subscription(
            id: 'xtream',
            name: 'Xtream',
            type: SubscriptionType.xtream,
            createdAt: DateTime(2020),
          ),
        ),
        vodCategoryFilterProvider.overrideWith(_Filter.new),
      ],
    );
    addTearDown(container.dispose);

    final movies = await container.read(public.moviesProvider.future);
    final series = await container.read(public.seriesProvider.future);

    expect(movies.map((movie) => movie.id), ['movie']);
    expect(series.map((item) => item.id), ['series']);
    await slowTracker.started.future;
    expect(slowTracker.calls, 2);

    release.complete();
    await slowTracker.finished.future;
  });

  test('catalogs are released only after writes and a verified index',
      () async {
    final release = Completer<void>();
    final tracker = _BlockingCategoryCountTracker(release);
    final api = _IndexedApi(const M3uPlaylist(
      channels: [],
      radios: [],
      movies: [],
      series: [],
    ),)
      ..movies.add(_movie('movie', 'shown'))
      ..series.add(_series('series', 'shown'));
    final cache = CatalogDiskCache.forTesting(dir.path);
    final db = CatalogDb.forTesting('${dir.path}\\indexed.db');
    databases.add(db);
    final bytes = Uint8List.fromList([1, 2, 3]);
    await cache.write('vod', 'key', bytes);
    await cache.write('series', 'key', bytes);
    await db.replaceMovies('key', CatalogDb.signatureOf(bytes, 1), api.movies);
    await db.replaceSeries('key', CatalogDb.signatureOf(bytes, 1), api.series);
    final container = ProviderContainer(
      overrides: [
        categoryCountTrackerProvider.overrideWithValue(tracker),
        catalogDatabaseProvider.overrideWithValue(db),
        split.catalogDiskCacheProvider.overrideWithValue(cache),
        public.apiServiceProvider.overrideWithValue(api),
        public.activeSubscriptionProvider.overrideWithValue(
          Subscription(
            id: 'xtream',
            name: 'Xtream',
            type: SubscriptionType.xtream,
            createdAt: DateTime(2020),
          ),
        ),
        vodCategoryFilterProvider.overrideWith(_Filter.new),
      ],
    );
    addTearDown(container.dispose);
    final listener = container.listen(public.moviesProvider, (_, __) {});
    final movies = container.read(public.moviesProvider.future);
    final series = container.read(public.seriesProvider.future);
    await tracker.started.future;
    expect((await movies).map((item) => item.id), ['movie']);
    expect((await series).map((item) => item.id), ['series']);
    await container.pump();
    expect(container.exists(public.moviesProvider), isTrue);
    expect(container.exists(public.seriesProvider), isTrue);

    release.complete();
    await tracker.finished.future;
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await container.pump();
    expect(container.exists(public.moviesProvider), isTrue);
    listener.close();
    for (var i = 0; i < 100; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await container.pump();
      if (!container.exists(public.moviesProvider) &&
          !container.exists(public.seriesProvider)) {
        break;
      }
    }
    expect(container.exists(public.moviesProvider), isFalse);
    expect(container.exists(public.seriesProvider), isFalse);
  });

  test('reload preserves category novelties', () async {
    const key = (subscriptionId: 'xtream', catalog: CategoryCatalog.movies);
    await tracker.record(
      key,
      [(id: 'old', categoryId: 'shown')],
      refresh: false,
    );
    final api = _Api(const M3uPlaylist(
      channels: [],
      radios: [],
      movies: [],
      series: [],
    ),)
      ..movies.addAll([_movie('old', 'shown'), _movie('new', 'shown')]);
    final container = ProviderContainer(
      overrides: [
        categoryCountTrackerProvider.overrideWithValue(tracker),
        public.apiServiceProvider.overrideWithValue(api),
        public.activeSubscriptionProvider.overrideWithValue(
          Subscription(
            id: 'xtream',
            name: 'Xtream',
            type: SubscriptionType.xtream,
            createdAt: DateTime(2020),
          ),
        ),
        vodCategoryFilterProvider.overrideWith(_Filter.new),
      ],
    );
    addTearDown(container.dispose);
    await container.read(public.moviesProvider.future);
    await tracker.waitForWrites();
    expect((await tracker.changes(key)).newIds, {'new'});
    container.invalidate(public.moviesProvider);

    await container.read(public.moviesProvider.future);
    await tracker.waitForWrites();
    expect((await tracker.changes(key)).newIds, {'new'});
  });

  for (final scenario in ['mismatch', 'no-cache', 'refresh']) {
    test('catalog fallback is retained without another request: $scenario',
        () async {
      final api = _IndexedApi(const M3uPlaylist(
        channels: [],
        radios: [],
        movies: [],
        series: [],
      ),)
        ..movies.add(_movie('movie', 'shown'));
      final cache = CatalogDiskCache.forTesting(dir.path);
      final db = CatalogDb.forTesting('${dir.path}\\fallback.db');
      databases.add(db);
      final bytes = Uint8List.fromList([1, 2, 3]);
      await db.replaceMovies(
          'key', CatalogDb.signatureOf(bytes, 1), api.movies,);
      if (scenario != 'no-cache') {
        await cache.write(
          'vod',
          'key',
          scenario == 'mismatch' ? Uint8List.fromList([9]) : bytes,
        );
      }
      final container = ProviderContainer(
        overrides: [
          categoryCountTrackerProvider.overrideWithValue(tracker),
          catalogDatabaseProvider.overrideWithValue(db),
          split.catalogDiskCacheProvider.overrideWithValue(cache),
          public.apiServiceProvider.overrideWithValue(api),
          public.activeSubscriptionProvider.overrideWithValue(
            Subscription(
              id: 'xtream',
              name: 'Xtream',
              type: SubscriptionType.xtream,
              createdAt: DateTime(2020),
            ),
          ),
          vodCategoryFilterProvider.overrideWith(_Filter.new),
        ],
      );
      addTearDown(container.dispose);
      ApiService.bypassCatalogCache = scenario == 'refresh';
      addTearDown(() => ApiService.bypassCatalogCache = false);
      await container.read(public.moviesProvider.future);
      await tracker.waitForWrites();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await container.pump();
      ApiService.bypassCatalogCache = false;
      expect(container.exists(public.moviesProvider), isTrue);
      await container.read(public.moviesProvider.future);
      expect(api.movieCalls, 1);
      if (scenario == 'refresh') {
        container.read(split.catalogReleaseQueueProvider).flush();
        for (var i = 0; i < 100; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          await container.pump();
          if (!container.exists(public.moviesProvider)) break;
        }
        expect(container.exists(public.moviesProvider), isFalse);
      }
    });
  }

  test('category write wait covers overlapping writes for the same key',
      () async {
    final writes = split.CatalogCountWrites();
    const key = (subscriptionId: 'sub', catalog: CategoryCatalog.movies);
    final first = Completer<bool>();
    final second = Completer<bool>();
    final firstWrite = writes.run(key, () => first.future);
    final secondWrite = writes.run(key, () => second.future);
    var settled = false;
    final wait = writes.waitFor(key).then((_) => settled = true);
    first.complete(true);
    await firstWrite;
    await Future<void>.delayed(Duration.zero);
    expect(settled, isFalse);
    second.complete(true);
    await secondWrite;
    await wait;
    expect(settled, isTrue);
    await writes.run(key, () async => false);
    expect(await writes.waitFor(key), isFalse);
    await writes.run(key, () async => true);
    expect(await writes.waitFor(key), isTrue);
  });

  test('queued releases are cancelled when their provider is disposed',
      () async {
    final queue = split.CatalogReleaseQueue();
    final token = Object();
    var calls = 0;
    ApiService.bypassCatalogCache = true;
    addTearDown(() => ApiService.bypassCatalogCache = false);
    queue.schedule(token, () async => calls++);
    queue.remove(token);
    ApiService.bypassCatalogCache = false;
    queue.flush();
    await Future<void>.delayed(Duration.zero);
    expect(calls, 0);
  });
}
