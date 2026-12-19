import 'dart:async';
import 'dart:collection';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:orbit_3d_flutter/core/utils/app_log.dart';
import 'package:orbit_3d_flutter/core/utils/logger_service.dart';
import 'package:orbit_3d_flutter/core/utils/staged_load.dart';
import 'package:orbit_3d_flutter/models/movie.dart';
import 'package:orbit_3d_flutter/models/movie_detail.dart';
import 'package:orbit_3d_flutter/models/series.dart';
import 'package:orbit_3d_flutter/models/series_detail.dart';
import 'package:orbit_3d_flutter/models/subscription.dart';
import 'package:orbit_3d_flutter/models/tmdb_rank_entry.dart';
import 'package:orbit_3d_flutter/providers/metadata_providers.dart';
import 'package:orbit_3d_flutter/providers/catalog_providers.dart';
import 'package:orbit_3d_flutter/providers/catalog_db_provider.dart';
import 'package:orbit_3d_flutter/providers/content_filter_provider.dart';
import 'package:orbit_3d_flutter/providers/core_providers.dart';
import 'package:orbit_3d_flutter/providers/subscription_provider.dart';
import 'package:orbit_3d_flutter/providers/tmdb_api_key_provider.dart';
import 'package:orbit_3d_flutter/providers/vod_category_filter_provider.dart';
import 'package:orbit_3d_flutter/services/metadata_enrichment_service.dart';
import 'package:orbit_3d_flutter/services/catalog_db.dart';

class _PosterRequestQueue {
  int _running = 0;
  final _waiting = Queue<Completer<void>>();

  Future<void> acquire() {
    if (_running < 3) {
      _running++;
      return Future.value();
    }
    final waiter = Completer<void>();
    _waiting.add(waiter);
    return waiter.future;
  }

  void release() {
    if (_waiting.isEmpty) {
      _running--;
    } else {
      _waiting.removeFirst().complete();
    }
  }
}

final _posterRequestQueueProvider = Provider((ref) => _PosterRequestQueue());
final _tmdbPosterRequestQueueProvider =
    Provider((ref) => _PosterRequestQueue());

/// Les recherches ne démarrent que pour les tuiles dont l'affiche manque ou
/// échoue, et restent liées à l'abonnement actif.
final movieXtreamPosterProvider =
    FutureProvider.autoDispose.family<String?, Movie>((ref, movie) async {
  final subscription = ref.watch(activeSubscriptionProvider);
  if (subscription == null) return null;
  final api = ref.watch(apiServiceProvider);
  final queue = ref.watch(_posterRequestQueueProvider);
  // Étage 3 : la jaquette de secours passe après la jaquette et les badges.
  if (!await StagedLoad.wait(ref, StagedLoad.fallbackPoster)) return null;
  await queue.acquire();
  try {
    if (!ref.mounted) return null;
    if (ref.read(activeSubscriptionProvider)?.id != subscription.id) {
      return null;
    }
    return await api.fetchMoviePosterFromXtream(movie, subscription);
  } finally {
    queue.release();
  }
});

final movieTmdbPosterProvider =
    FutureProvider.autoDispose.family<String?, Movie>((ref, movie) async {
  ref.watch(tmdbApiKeyOverrideProvider);
  final tmdb = ref.watch(tmdbServiceProvider);
  if (!tmdb.hasApiKey || movie.title.trim().isEmpty) return null;
  final queue = ref.watch(_tmdbPosterRequestQueueProvider);
  await queue.acquire();
  try {
    if (!ref.mounted) return null;
    var entry = await tmdb.searchMovieLight(
      movie.title,
      year: movie.year > 0 ? movie.year : null,
    );
    if (ref.mounted &&
        (entry == null || entry.posterUrl.isEmpty) &&
        movie.year > 0) {
      entry = await tmdb.searchMovieLight(movie.title);
    }
    return entry?.posterUrl;
  } finally {
    queue.release();
  }
});

/// Enrichit au plus 30 films dépourvus de poster ou de note par passage.
/// Le cache TMDB permet de reprendre au passage suivant sans rejouer le réseau.
final vodGridEnrichmentsProvider =
    FutureProvider.autoDispose<Map<String, TmdbRankEntry>>((ref) async {
  ref.watch(tmdbApiKeyOverrideProvider);
  const maxEnrichmentsPerPass = 30;
  final tmdb = ref.watch(tmdbServiceProvider);
  if (!tmdb.hasApiKey) return const <String, TmdbRankEntry>{};
  final key = await ref.watch(catalogDbKeyProvider(CatalogKind.vod).future);
  if (!ref.mounted) return const <String, TmdbRankEntry>{};
  List<Movie>? indexed;
  if (key != null) {
    final parental = ref.watch(contentFilterProvider);
    final hidden = ref.watch(vodCategoryFilterProvider).hiddenVodCategoryIds;
    indexed = await ref.read(catalogDatabaseProvider).moviesNeedingEnrichment(
          key,
          filter: CatalogFilter(
            hiddenCategories: hidden,
            hiddenContentIds: parental.hiddenContentIds,
            hideAdultContent: parental.hideAdultContent,
            hideViolentContent: parental.hideViolentContent,
          ),
        );
    if (!ref.mounted) return const <String, TmdbRankEntry>{};
  }
  final movies = indexed ?? ref.watch(moviesProvider).value ?? const <Movie>[];
  if (movies.isEmpty) return const <String, TmdbRankEntry>{};

  final result = <String, TmdbRankEntry>{};
  var enriched = 0;
  for (final movie in movies) {
    final needsEnrichment = movie.posterUrl.isEmpty || movie.rating <= 0;
    if (!needsEnrichment) continue;
    if (enriched >= maxEnrichmentsPerPass) break;

    final entry = await tmdb.searchMovieLight(
      movie.title,
      year: movie.year > 0 ? movie.year : null,
    );
    enriched++;
    if (entry == null) continue;
    result[movie.id] = entry;
  }
  return result;
});

final enrichmentServiceProvider = Provider<MetadataEnrichmentService>((ref) {
  return MetadataEnrichmentService(
    api: ref.watch(apiServiceProvider),
    tmdb: ref.watch(tmdbServiceProvider),
    tvmaze: ref.watch(tvmazeServiceProvider),
    omdb: ref.watch(omdbServiceProvider),
  );
});

final detailCatalogDbProvider =
    Provider<CatalogDb>((ref) => CatalogDb.instance);

class _DetailRetentionCache {
  static const _maximumIdleDetails = 50;
  final _idle = <Object, void Function()>{};

  void retain(Object key, void Function() evict) {
    _idle.remove(key);
    _idle[key] = evict;
    if (_idle.length > _maximumIdleDetails) {
      final oldest = _idle.keys.first;
      _idle.remove(oldest)?.call();
    }
  }

  void remove(Object key) => _idle.remove(key);
}

final _detailRetentionCacheProvider =
    Provider((ref) => _DetailRetentionCache());

void _retainDetailBriefly(Ref ref) {
  final cache = ref.watch(_detailRetentionCacheProvider);
  final key = Object();
  final link = ref.keepAlive();
  Timer? timer;
  ref.onCancel(() {
    cache.retain(key, link.close);
    timer = Timer(const Duration(minutes: 5), () {
      cache.remove(key);
      link.close();
    });
  });
  ref.onResume(() {
    timer?.cancel();
    timer = null;
    cache.remove(key);
  });
  ref.onDispose(() {
    timer?.cancel();
    cache.remove(key);
  });
}

/// Chaque étape est bornée : l'enrichissement (panel, TMDB, OMDb, TVmaze) est un
/// bonus, il ne doit jamais empêcher d'ouvrir la fiche. Sans ces bornes, une
/// source qui ne répond pas laissait la fiche sur son écran de chargement.
const _detailLocalTimeout = Duration(seconds: 8);
const _detailEnrichTimeout = Duration(seconds: 20);

/// Conserve au plus 50 fiches inutilisées pendant cinq minutes.
final movieDetailProvider =
    FutureProvider.autoDispose.family<MovieDetail, Movie>((ref, movie) async {
  _retainDetailBriefly(ref);
  ref.watch(tmdbApiKeyOverrideProvider);
  final subscription = ref.watch(activeSubscriptionProvider);
  final isM3u = subscription?.type == SubscriptionType.m3u;
  final enrichment = ref.watch(enrichmentServiceProvider);
  final watch = Stopwatch()..start();
  var source = movie;
  if (movie.isCatalogSummary && isM3u) {
    final movies = await ref.watch(moviesProvider.future);
    if (!ref.mounted) throw StateError('Fiche abandonnée.');
    source = movies.where((item) => item.id == movie.id).firstOrNull ?? movie;
  } else if (movie.isCatalogSummary &&
      subscription != null &&
      subscription.type == SubscriptionType.xtream) {
    final api = ref.watch(apiServiceProvider);
    final db = ref.watch(detailCatalogDbProvider);
    try {
      final key = await api
          .resolveSubscriptionCacheKey()
          .timeout(_detailLocalTimeout);
      if (key != null) {
        source = await db
                .fullMovie(key, movie.id)
                .timeout(_detailLocalTimeout) ??
            movie;
      }
    } catch (error) {
      LoggerService.instance.error(
        'Fiche locale indisponible : ${error.runtimeType}',
        tag: 'catalog',
      );
    }
  }
  logDiag('DETAIL movie step=local ms=${watch.elapsedMilliseconds}');
  if (!ref.mounted) throw StateError('Fiche abandonnée.');
  final base = source;
  final detail = await enrichment.enrichMovie(base).timeout(
    _detailEnrichTimeout,
    onTimeout: () {
      logDiag('DETAIL movie step=enrich timeout');
      return MovieDetail.fromMovie(base);
    },
  );
  logDiag('DETAIL movie step=done ms=${watch.elapsedMilliseconds}');
  return isM3u && detail.dataSource == 'xtream'
      ? detail.copyWith(dataSource: 'm3u')
      : detail;
});

/// Les fiches de séries partagent la limite avec celles des films.
final seriesDetailProvider = FutureProvider.autoDispose
    .family<SeriesDetail, Series>((ref, series) async {
  _retainDetailBriefly(ref);
  ref.watch(tmdbApiKeyOverrideProvider);
  final isM3u =
      ref.watch(activeSubscriptionProvider)?.type == SubscriptionType.m3u;
  final detail = await ref
      .watch(enrichmentServiceProvider)
      .enrichSeries(series)
      .timeout(
    _detailEnrichTimeout,
    onTimeout: () {
      logDiag('DETAIL series step=enrich timeout');
      return SeriesDetail.fromSeries(series);
    },
  );
  return isM3u && detail.dataSource == 'xtream'
      ? detail.copyWith(dataSource: 'm3u')
      : detail;
});
