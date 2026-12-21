import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:orbit_3d_flutter/core/utils/image_cache_config.dart';
import 'package:orbit_3d_flutter/core/utils/poster_prefetcher.dart';
import 'package:orbit_3d_flutter/models/favorite_entry.dart';
import 'package:orbit_3d_flutter/models/subscription.dart';
import 'package:orbit_3d_flutter/providers/catalog_db_provider.dart';
import 'package:orbit_3d_flutter/providers/favorites_provider.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/providers/recently_watched_provider.dart';
import 'package:orbit_3d_flutter/providers/vod_category_filter_provider.dart';
import 'package:orbit_3d_flutter/services/catalog_db.dart';

/// Abonnements/profils déjà préchauffés dans ce processus.
final Set<String> _warmedScopes = <String>{};

@visibleForTesting
void resetStartupPosterWarmupForTest() => _warmedScopes.clear();

const int _gridPosterCount = 36;
const int _shortcutPosterCount = 24;

/// Prépare, en arrière-plan et une seule fois par abonnement et par processus,
/// le cache disque des affiches que l'utilisateur voit en premier : la
/// première page des grilles Films et Séries (catégorie « Tout », tri par
/// défaut), puis les favoris et les titres récents.
///
/// Le cache est d'abord ramené sous son budget disque. Le téléchargement est
/// volontairement discret (4 connexions) et ne bloque aucun écran : l'accueil
/// s'affiche tout de suite, et la grille retrouve ses affiches sur disque.
///
/// Toutes les lectures de providers ont lieu avant le premier `await` : la
/// tâche reste valide même si l'accueil est quitté entre-temps.
Future<void> startStartupPosterWarmup(WidgetRef ref, {int? decodeWidth}) async {
  final subscription = ref.read(activeSubscriptionProvider);
  if (subscription == null || subscription.type == SubscriptionType.m3u) {
    return;
  }
  final profileId = ref.read(currentProfileProvider)?.id ?? '';
  final scope = '${subscription.id}|$profileId';
  if (!_warmedScopes.add(scope)) return;

  final parental = ref.read(contentFilterProvider);
  final categories = ref.read(vodCategoryFilterProvider);
  final session = ref.read(cloudflareSessionProvider);
  // Rejet absorbé tout de suite : un futur non attendu qui échoue ne doit pas
  // remonter comme erreur non gérée.
  Future<String?> keyOrNull(CatalogKind kind) => ref
      .read(catalogDbKeyProvider(kind).future)
      .then<String?>((key) => key, onError: (Object _) => null);
  final vodKey = keyOrNull(CatalogKind.vod);
  final seriesKey = keyOrNull(CatalogKind.series);
  final shortcuts = <String>[
    ...ref
        .read(favoritesProvider)
        .values
        .where((e) => e.type == ContentType.vod || e.type == ContentType.series)
        .map((e) => e.posterUrl)
        .take(_shortcutPosterCount),
    ...ref
        .read(recentlyWatchedProvider)
        .values
        .where((e) => e.type == ContentType.vod || e.type == ContentType.series)
        .map((e) => e.posterUrl)
        .take(_shortcutPosterCount),
  ];

  try {
    final trimmed = await OrbitCacheManager.shared.trimToBudget();
    if (trimmed > 0) {
      debugPrint('[StartupPosterWarmup] cache trimmed: ${trimmed ~/ 1024} Ko');
    }

    final urls = <String>[];
    final db = CatalogDb.instance;
    final vod = await vodKey;
    final seriesDb = await seriesKey;
    if (vod == null && seriesDb == null) {
      // Catalogue pas encore écrit : on retentera au prochain accueil.
      _warmedScopes.remove(scope);
      return;
    }
    if (vod != null) {
      final movies = await db.queryMovies(
        vod,
        filter: CatalogFilter(
          hiddenCategories: categories.hiddenVodCategoryIds,
          hiddenContentIds: parental.hiddenContentIds,
          hideAdultContent: parental.hideAdultContent,
          hideViolentContent: parental.hideViolentContent,
        ),
        sort: CatalogSort.recentlyAdded,
        limit: _gridPosterCount,
        offset: 0,
      );
      urls.addAll(movies.map((m) => m.posterUrl));
    }
    if (seriesDb != null) {
      final series = await db.querySeries(
        seriesDb,
        filter: CatalogFilter(
          hiddenCategories: categories.hiddenSeriesCategoryIds,
          hiddenContentIds: parental.hiddenContentIds,
          hideAdultContent: parental.hideAdultContent,
          hideViolentContent: parental.hideViolentContent,
        ),
        sort: CatalogSort.recentlyAdded,
        limit: _gridPosterCount,
        offset: 0,
      );
      urls.addAll(series.map((s) => s.coverUrl));
    }
    urls.addAll(shortcuts);

    PosterPrefetcher(maxConcurrent: 4).prefetch(
      urls.where((u) => u.isNotEmpty).toSet(),
      headersFor: (url) => posterHeadersForSession(session, url),
      decodeWidth: decodeWidth,
    );
  } catch (e) {
    // Optimisation opportuniste : les grilles chargent de toute façon.
    _warmedScopes.remove(scope);
    debugPrint('[StartupPosterWarmup] ignored error: $e');
  }
}
