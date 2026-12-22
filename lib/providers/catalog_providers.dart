import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:orbit_3d_flutter/core/utils/catalog_diagnostic.dart';
import 'package:orbit_3d_flutter/core/utils/logger_service.dart';
import 'package:orbit_3d_flutter/core/utils/safe_async.dart';
import 'package:orbit_3d_flutter/models/category.dart';
import 'package:orbit_3d_flutter/models/channel.dart';
import 'package:orbit_3d_flutter/models/m3u_playlist.dart';
import 'package:orbit_3d_flutter/models/movie.dart';
import 'package:orbit_3d_flutter/models/movie_compact.dart';
import 'package:orbit_3d_flutter/models/series.dart';
import 'package:orbit_3d_flutter/models/series_compact.dart';
import 'package:orbit_3d_flutter/models/subscription.dart';
import 'package:orbit_3d_flutter/providers/catalog_retry_policy.dart';
import 'package:orbit_3d_flutter/providers/catalog_db_provider.dart';
import 'package:orbit_3d_flutter/providers/category_change_provider.dart';
import 'package:orbit_3d_flutter/providers/content_filter_provider.dart';
import 'package:orbit_3d_flutter/providers/core_providers.dart';
import 'package:orbit_3d_flutter/providers/subscription_provider.dart';
import 'package:orbit_3d_flutter/providers/vod_category_filter_provider.dart';
import 'package:orbit_3d_flutter/services/api_service.dart';
import 'package:orbit_3d_flutter/services/catalog_db.dart';
import 'package:orbit_3d_flutter/services/catalog_disk_cache.dart';

class CatalogCountWrites {
  final _pending = <CategoryChangeKey, Set<Future<bool>>>{};
  final _failed = <CategoryChangeKey>{};

  Future<void> run(CategoryChangeKey key, Future<bool> Function() write) {
    if (_pending[key]?.isNotEmpty != true) _failed.remove(key);
    final pending = _pending.putIfAbsent(key, () => <Future<bool>>{});
    late final Future<bool> tracked;
    tracked = write().then((success) {
      if (!success) _failed.add(key);
      return success;
    }).whenComplete(() {
      pending.remove(tracked);
      if (pending.isEmpty) _pending.remove(key);
    });
    pending.add(tracked);
    return tracked.then((_) {});
  }

  Future<bool> waitFor(CategoryChangeKey key) async {
    while (_pending[key]?.isNotEmpty ?? false) {
      await Future.wait(List.of(_pending[key]!));
    }
    return !_failed.contains(key);
  }
}

final catalogCountWritesProvider = Provider<CatalogCountWrites>(
  (ref) => CatalogCountWrites(),
);

final catalogDiskCacheProvider = Provider<CatalogDiskCache>(
  (ref) => CatalogDiskCache.instance,
);

class CatalogReleaseQueue {
  final _pending = <Object, Future<void> Function()>{};

  void schedule(Object token, Future<void> Function() release) {
    _pending[token] = release;
    flush();
  }

  void remove(Object token) => _pending.remove(token);

  void flush() {
    if (ApiService.bypassCatalogCache) return;
    final releases = List.of(_pending.values);
    _pending.clear();
    for (final release in releases) {
      unawaited(release());
    }
  }
}

final catalogReleaseQueueProvider = Provider<CatalogReleaseQueue>(
  (ref) => CatalogReleaseQueue(),
);

Future<void> _recordCategoryCounts(
  Ref ref,
  CategoryChangeKey key,
  Iterable<CatalogItemIdentity> items,
) {
  if (!ref.mounted) return Future<void>.value();
  final tracker = ref.read(categoryCountTrackerProvider);
  final writes = ref.read(catalogCountWritesProvider);
  final refresh = ApiService.bypassCatalogCache;
  return writes.run(key, () async {
    try {
      await tracker.record(key, items, refresh: refresh);
      if (ref.mounted) ref.invalidate(categoryIncreasesProvider(key));
      return true;
    } catch (error, stack) {
      LoggerService.instance.error(
        'Impossible de sauvegarder les changements de catégories : $error',
        tag: 'catalog',
        error: error,
      );
      LoggerService.instance.error('$stack', tag: 'catalog');
      return false;
    }
  });
}

Future<void> _releaseWhenIndexed(
  Ref ref,
  Subscription? subscription,
  CatalogKind kind,
  void Function() release,
) async {
  if (subscription == null) {
    release();
    return;
  }
  if (subscription.type != SubscriptionType.xtream) {
    return;
  }
  try {
    final api = ref.read(apiServiceProvider);
    final db = ref.read(catalogDatabaseProvider);
    final cache = ref.read(catalogDiskCacheProvider);
    final countsSaved = await ref.read(catalogCountWritesProvider).waitFor(
      (
        subscriptionId: subscription.id,
        catalog: kind == CatalogKind.vod
            ? CategoryCatalog.movies
            : CategoryCatalog.series,
      ),
    );
    if (!countsSaved) return;
    await api.waitForCatalogSyncs();
    if (!ref.mounted || ApiService.bypassCatalogCache || !db.isAvailable) {
      return;
    }
    final key = await api.resolveSubscriptionCacheKey();
    if (key == null) return;
    final digest = await cache.freshSha256(
      kind == CatalogKind.vod ? 'vod' : 'series',
      key,
    );
    if (digest == null || !await db.matchesCompleteDigest(kind, key, digest)) {
      return;
    }
    if (ref.mounted &&
        !ApiService.bypassCatalogCache &&
        ref.read(activeSubscriptionProvider)?.id == subscription.id) {
      release();
    }
  } catch (error, stack) {
    LoggerService.instance.error(
      'Impossible de vérifier le catalogue local : $error',
      tag: 'catalog',
      error: error,
    );
    LoggerService.instance.error('$stack', tag: 'catalog');
  }
}

final m3uParsingEventsProvider = Provider<StreamController<void>>((ref) {
  final controller = StreamController<void>.broadcast(sync: true);
  ref.onDispose(() => unawaited(controller.close()));
  return controller;
});

final m3uPlaylistProvider = FutureProvider<M3uPlaylist>(
  (ref) async {
    final sub = ref.watch(activeSubscriptionProvider);
    if (sub == null || sub.type != SubscriptionType.m3u) {
      return const M3uPlaylist(
        channels: <Channel>[],
        radios: <Channel>[],
        movies: <Movie>[],
        series: <Series>[],
      );
    }
    final url = sub.m3uUrl;
    if (url == null || url.isEmpty) {
      throw StateError('L’URL de la playlist M3U est manquante.');
    }
    final parsingEvents = ref.read(m3uParsingEventsProvider);
    return ref.watch(apiServiceProvider).fetchM3uPlaylist(
      url,
      onParsing: () {
        if (ref.mounted) parsingEvents.add(null);
      },
    );
  },
  retry: catalogRetryUnlessRateLimited,
);

/// Clé de masquage d'une chaîne live : l'identifiant de catégorie du panel, ou
/// à défaut le libellé de groupe (playlists M3U sans identifiant).
String liveCategoryKey(Channel c) =>
    c.categoryId.isNotEmpty ? c.categoryId : c.groupLabel;

/// Chaînes live NON filtrées par le masquage de catégories (sert aux réglages).
final liveChannelsAllProvider = FutureProvider<List<Channel>>(
  (ref) async {
    final filter = ref.watch(contentFilterProvider);
    final sub = ref.watch(activeSubscriptionProvider);
    if (sub == null) return const <Channel>[];
    if (sub.type == SubscriptionType.m3u) {
      final playlist = await ref.watch(m3uPlaylistProvider.future);
      return filter.visibleList(playlist.channels);
    }
    final api = ref.watch(apiServiceProvider);
    final channels = await traceCatalogStep(
      'live',
      'provider_fetch',
      api.fetchLiveChannels,
    );
    return traceCatalogStep(
      'live',
      'parental_filter',
      () async => filter.visibleList(channels),
    );
  },
  retry: catalogRetryUnlessRateLimited,
);

final liveChannelsProvider = FutureProvider<List<Channel>>(
  (ref) async {
    final all = await traceCatalogStep(
      'live',
      'all_provider',
      () => ref.watch(liveChannelsAllProvider.future),
    );
    final hidden = ref.watch(
      vodCategoryFilterProvider.select((f) => f.hiddenLiveCategoryIds),
    );
    if (hidden.isEmpty) return all;
    return all
        .where((c) => !hidden.contains(liveCategoryKey(c)))
        .toList(growable: false);
  },
);

Future<List<Movie>> _loadMovies(Ref ref) async {
  final filter = ref.watch(contentFilterProvider);
  final sub = ref.watch(activeSubscriptionProvider);
  if (sub == null) return const <Movie>[];
  if (sub.type == SubscriptionType.m3u) {
    return traceCatalogStep('vod', 'playlist', () async {
      final playlist = await ref.watch(m3uPlaylistProvider.future);
      final counts = _recordCategoryCounts(
        ref,
        (subscriptionId: sub.id, catalog: CategoryCatalog.movies),
        playlist.movies.map((m) => (
              id: movieChangeId(m, isM3u: true),
              categoryId: m.categoryId,
            ),),
      );
      unawaited(counts);
      return filter.visibleList(playlist.movies);
    });
  }
  final api = ref.watch(apiServiceProvider);
  // Journalisation explicite des deux étapes : « erreur de chargement » dans
  // la section Films pouvait venir soit du réseau, soit du parsing
  // (`filter.visibleList`), et rien ne le distinguait. On trace donc chacune.
  final result = await safeAsync<List<Movie>>(
    () => traceCatalogStep('vod', 'provider_fetch', api.fetchMovies),
    context: 'moviesProvider.fetch',
  );
  if (result.isFailure) {
    LoggerService.instance.error(
      'moviesProvider: échec réseau '
      '(${result.valueOrNull?.length ?? 0} films) : ${result.errorOrNull}',
      tag: 'vod',
      error: result.errorOrNull,
    );
    throw result.errorOrNull!;
  }
  final hiddenVod = ref.watch(
    vodCategoryFilterProvider.select((f) => f.hiddenVodCategoryIds),
  );
  final fetched = result.valueOrNull ?? const <Movie>[];
  final counts = _recordCategoryCounts(
    ref,
    (subscriptionId: sub.id, catalog: CategoryCatalog.movies),
    fetched.map(
      (m) => (id: movieChangeId(m, isM3u: false), categoryId: m.categoryId),
    ),
  );
  unawaited(counts);
  try {
    return [
      for (final movie in fetched)
        if (!hiddenVod.contains(movie.categoryId) &&
            !filter.isHiddenMovie(movie))
          movie,
    ];
  } catch (e, st) {
    LoggerService.instance.error(
      'moviesProvider: échec du filtrage sur ${fetched.length} films',
      tag: 'vod',
    );
    LoggerService.instance.error('$st', tag: 'vod');
    rethrow;
  }
}

final moviesProvider = FutureProvider.autoDispose<List<Movie>>(
  (ref) async {
    final link = ref.keepAlive();
    final subscription = ref.watch(activeSubscriptionProvider);
    final queue = ref.read(catalogReleaseQueueProvider);
    final token = Object();
    ref.onDispose(() => queue.remove(token));
    try {
      final movies = await _loadMovies(ref);
      if (ref.mounted) {
        queue.schedule(
            token,
            () => _releaseWhenIndexed(
                  ref,
                  subscription,
                  CatalogKind.vod,
                  link.close,
                ),);
      }
      return movies;
    } catch (_) {
      link.close();
      rethrow;
    }
  },
  retry: catalogRetryUnlessRateLimited,
);

/// Catégories Live TV extraites des group-titres M3U (pour playlists M3U)
final liveCategoriesFromM3UProvider =
    FutureProvider<List<MediaCategory>>((ref) async {
  final sub = ref.watch(activeSubscriptionProvider);
  if (sub == null || sub.type != SubscriptionType.m3u) return const [];
  final playlist = await ref.watch(m3uPlaylistProvider.future);
  return _m3uCategories(playlist.channels.map((item) => item.categoryId));
});

final vodCategoriesProvider = FutureProvider<List<MediaCategory>>(
  (ref) async {
    final api = ref.watch(apiServiceProvider);
    // Dépend de l'abonnement actif pour recharger les catégories VOD
    final sub = ref.watch(activeSubscriptionProvider);
    if (sub == null) return const [];
    if (sub.type == SubscriptionType.m3u) {
      final playlist = await ref.watch(m3uPlaylistProvider.future);
      return _m3uCategories(playlist.movies.map((item) => item.categoryId));
    }
    return api.fetchVodCategories();
  },
  retry: catalogRetryUnlessRateLimited,
);

final seriesCategoriesProvider = FutureProvider<List<MediaCategory>>(
  (ref) async {
    final api = ref.watch(apiServiceProvider);
    final sub = ref.watch(activeSubscriptionProvider);
    if (sub == null) return const [];
    if (sub.type == SubscriptionType.m3u) {
      final playlist = await ref.watch(m3uPlaylistProvider.future);
      return _m3uCategories(playlist.series.map((item) => item.categoryId));
    }
    return api.fetchSeriesCategories();
  },
  retry: catalogRetryUnlessRateLimited,
);

Future<List<Series>> _loadSeries(Ref ref) async {
  final filter = ref.watch(contentFilterProvider);
  final sub = ref.watch(activeSubscriptionProvider);
  if (sub == null) return const <Series>[];
  if (sub.type == SubscriptionType.m3u) {
    return traceCatalogStep('series', 'playlist', () async {
      final playlist = await ref.watch(m3uPlaylistProvider.future);
      final counts = _recordCategoryCounts(
        ref,
        (subscriptionId: sub.id, catalog: CategoryCatalog.series),
        playlist.series.map((s) => (id: s.id, categoryId: s.categoryId)),
      );
      unawaited(counts);
      return filter.visibleList(playlist.series);
    });
  }
  final api = ref.watch(apiServiceProvider);
  final hiddenSeries = ref.watch(
    vodCategoryFilterProvider.select((f) => f.hiddenSeriesCategoryIds),
  );
  final fetched =
      await traceCatalogStep('series', 'provider_fetch', api.fetchSeries);
  final counts = _recordCategoryCounts(
    ref,
    (subscriptionId: sub.id, catalog: CategoryCatalog.series),
    fetched.map((s) => (id: s.id, categoryId: s.categoryId)),
  );
  unawaited(counts);
  return [
    for (final series in fetched)
      if (!hiddenSeries.contains(series.categoryId) &&
          !filter.isHiddenSeries(series))
        series,
  ];
}

final seriesProvider = FutureProvider.autoDispose<List<Series>>(
  (ref) async {
    final link = ref.keepAlive();
    final subscription = ref.watch(activeSubscriptionProvider);
    final queue = ref.read(catalogReleaseQueueProvider);
    final token = Object();
    ref.onDispose(() => queue.remove(token));
    try {
      final series = await _loadSeries(ref);
      if (ref.mounted) {
        queue.schedule(
            token,
            () => _releaseWhenIndexed(
                  ref,
                  subscription,
                  CatalogKind.series,
                  link.close,
                ),);
      }
      return series;
    } catch (_) {
      link.close();
      rethrow;
    }
  },
  retry: catalogRetryUnlessRateLimited,
);

final seriesInfoProvider =
    FutureProvider.autoDispose.family<Series, String>((ref, seriesId) async {
  final sub = ref.watch(activeSubscriptionProvider);
  if (sub?.type == SubscriptionType.m3u) {
    final playlist = await ref.watch(m3uPlaylistProvider.future);
    final series = playlist.series;
    for (final item in series) {
      if (item.id == seriesId) return item;
    }
    throw StateError('Série M3U introuvable dans la playlist.');
  }
  final api = ref.watch(apiServiceProvider);
  return api.fetchSeriesInfo(seriesId);
});

// ==================== CATALOGUES COMPACTS (économie RAM) ====================
//
// Les catalogues complets restent disponibles comme repli lorsque l'index
// SQLite ne contient pas une génération complète et classifiée.

/// Garde un catalogue compact en mémoire quelques minutes après sa dernière
/// utilisation : rouvrir « Favoris » ne relit plus tout le catalogue.
void _keepAliveBriefly(Ref ref) {
  final link = ref.keepAlive();
  Timer? timer;
  ref.onCancel(() {
    timer = Timer(const Duration(minutes: 5), link.close);
  });
  ref.onResume(() => timer?.cancel());
  ref.onDispose(() => timer?.cancel());
}

/// Films projetés en modèle compact pour la navigation.
final moviesCompactProvider =
    FutureProvider.autoDispose<List<MovieCompact>>((ref) async {
  _keepAliveBriefly(ref);
  final parental = ref.watch(contentFilterProvider);
  final hidden = ref.watch(vodCategoryFilterProvider).hiddenVodCategoryIds;
  final key = await ref.watch(catalogDbKeyProvider(CatalogKind.vod).future);
  if (!ref.mounted) return const [];
  if (key != null) {
    final indexed = await ref.read(catalogDatabaseProvider).compactMovies(
          key,
          filter: CatalogFilter(
            hiddenCategories: hidden,
            hiddenContentIds: parental.hiddenContentIds,
            hideAdultContent: parental.hideAdultContent,
            hideViolentContent: parental.hideViolentContent,
          ),
          stillValid: () => ref.mounted,
        );
    if (!ref.mounted) return const [];
    if (indexed != null) return indexed;
  }
  final movies = await ref.watch(moviesProvider.future);
  return [
    for (final movie in movies)
      if (!hidden.contains(movie.categoryId)) MovieCompact.fromMovie(movie),
  ];
});

/// Séries projetées en modèle compact pour la navigation.
final seriesCompactProvider =
    FutureProvider.autoDispose<List<SeriesCompact>>((ref) async {
  _keepAliveBriefly(ref);
  final parental = ref.watch(contentFilterProvider);
  final hidden = ref.watch(vodCategoryFilterProvider).hiddenSeriesCategoryIds;
  final key = await ref.watch(catalogDbKeyProvider(CatalogKind.series).future);
  if (!ref.mounted) return const [];
  if (key != null) {
    final indexed = await ref.read(catalogDatabaseProvider).compactSeries(
          key,
          filter: CatalogFilter(
            hiddenCategories: hidden,
            hiddenContentIds: parental.hiddenContentIds,
            hideAdultContent: parental.hideAdultContent,
            hideViolentContent: parental.hideViolentContent,
          ),
          stillValid: () => ref.mounted,
        );
    if (!ref.mounted) return const [];
    if (indexed != null) return indexed;
  }
  final series = await ref.watch(seriesProvider.future);
  return [
    for (final item in series)
      if (!hidden.contains(item.categoryId)) SeriesCompact.fromSeries(item),
  ];
});

/// Clé stable pour un ensemble d'identifiants : les `family` de Riverpod sont
/// indexées par égalité, et un `Set` n'en a pas par valeur.
String catalogIdsKey(Iterable<String> ids) =>
    (ids.where((id) => id.isNotEmpty).toSet().toList()..sort()).join('\n');

/// Films demandés par identifiant (favoris, téléchargements…), sans relire
/// tout le catalogue.
///
/// La page Favoris passait par [moviesCompactProvider] : 100 000 lectures
/// aléatoires sur la TV, plus de cinq minutes de « Chargement… » dès qu'une
/// catégorie est masquée (la classification des favoris l'exige). Ici, une
/// requête sur la clé primaire ne lit que les favoris. Le catalogue compact
/// ne sert plus que de repli, quand l'index SQLite n'est pas disponible.
final moviesByIdsProvider = FutureProvider.autoDispose
    .family<Map<String, MovieCompact>, String>((ref, idsKey) async {
  if (idsKey.isEmpty) return const <String, MovieCompact>{};
  final ids = idsKey.split('\n').toSet();
  final parental = ref.watch(contentFilterProvider);
  final hidden = ref.watch(
    vodCategoryFilterProvider.select((f) => f.hiddenVodCategoryIds),
  );
  final key = await ref.watch(catalogDbKeyProvider(CatalogKind.vod).future);
  if (!ref.mounted) return const <String, MovieCompact>{};
  if (key != null) {
    final movies = await ref.read(catalogDatabaseProvider).queryMovies(
          key,
          filter: CatalogFilter(
            onlyIds: ids,
            hiddenCategories: hidden,
            hiddenContentIds: parental.hiddenContentIds,
            hideAdultContent: parental.hideAdultContent,
            hideViolentContent: parental.hideViolentContent,
          ),
          limit: ids.length,
        );
    return {for (final m in movies) m.id: MovieCompact.fromMovie(m)};
  }
  final all = await ref.watch(moviesCompactProvider.future);
  return {
    for (final m in all)
      if (ids.contains(m.id)) m.id: m,
  };
});

/// Séries demandées par identifiant ; voir [moviesByIdsProvider].
final seriesByIdsProvider = FutureProvider.autoDispose
    .family<Map<String, SeriesCompact>, String>((ref, idsKey) async {
  if (idsKey.isEmpty) return const <String, SeriesCompact>{};
  final ids = idsKey.split('\n').toSet();
  final parental = ref.watch(contentFilterProvider);
  final hidden = ref.watch(
    vodCategoryFilterProvider.select((f) => f.hiddenSeriesCategoryIds),
  );
  final key = await ref.watch(catalogDbKeyProvider(CatalogKind.series).future);
  if (!ref.mounted) return const <String, SeriesCompact>{};
  if (key != null) {
    final series = await ref.read(catalogDatabaseProvider).querySeries(
          key,
          filter: CatalogFilter(
            onlyIds: ids,
            hiddenCategories: hidden,
            hiddenContentIds: parental.hiddenContentIds,
            hideAdultContent: parental.hideAdultContent,
            hideViolentContent: parental.hideViolentContent,
          ),
          limit: ids.length,
        );
    return {for (final s in series) s.id: SeriesCompact.fromSeries(s)};
  }
  final all = await ref.watch(seriesCompactProvider.future);
  return {
    for (final s in all)
      if (ids.contains(s.id)) s.id: s,
  };
});

List<MediaCategory> _m3uCategories(Iterable<String> categoryIds) {
  final counts = <String, int>{};
  for (final id in categoryIds) {
    if (id.isNotEmpty) {
      counts.update(id, (count) => count + 1, ifAbsent: () => 1);
    }
  }
  return counts.entries
      .map(
        (entry) => MediaCategory(
          id: entry.key,
          name: entry.key,
          count: entry.value,
        ),
      )
      .toList()
    ..sort((a, b) => a.name.compareTo(b.name));
}

final radioChannelsProvider = FutureProvider<List<Channel>>(
  (ref) async {
    final sub = ref.watch(activeSubscriptionProvider);
    if (sub == null) return const <Channel>[];
    if (sub.type == SubscriptionType.m3u) {
      final playlist = await ref.watch(m3uPlaylistProvider.future);
      return playlist.radios;
    }
    final api = ref.watch(apiServiceProvider);
    return api.fetchRadioChannels();
  },
  retry: catalogRetryUnlessRateLimited,
);
