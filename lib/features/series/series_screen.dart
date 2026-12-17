import 'dart:math' as math;
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:orbit_3d_flutter/core/utils/poster_prefetcher.dart';
import 'package:orbit_3d_flutter/core/widgets/directional_focus_boundary.dart';
import 'package:orbit_3d_flutter/core/widgets/poster_warmup_gate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:orbit_3d_flutter/core/widgets/dpad_search_field.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_focus.dart';
import 'package:orbit_3d_flutter/core/widgets/widgets.dart';
import 'package:orbit_3d_flutter/core/widgets/catalog_preview_grid.dart';
import 'package:orbit_3d_flutter/services/catalog_preview_cache.dart';
import 'package:orbit_3d_flutter/core/services/media_library_manager.dart';
import 'package:orbit_3d_flutter/core/services/affinity_sorter.dart';
import 'package:orbit_3d_flutter/features/settings/widgets/sort_options_dialog.dart';
import 'package:orbit_3d_flutter/features/settings/widgets/sort_toolbar_buttons.dart';
import 'package:orbit_3d_flutter/models/category.dart';
import 'package:orbit_3d_flutter/models/favorite_entry.dart';
import 'package:orbit_3d_flutter/models/series.dart';
import 'package:orbit_3d_flutter/models/recommendation.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/providers/catalog_db_provider.dart';
import 'package:orbit_3d_flutter/providers/category_change_provider.dart';
import 'package:orbit_3d_flutter/services/catalog_db.dart';
import 'package:orbit_3d_flutter/providers/vod_category_filter_provider.dart';
import 'package:orbit_3d_flutter/providers/matchmaking_provider.dart';
import 'package:orbit_3d_flutter/core/utils/virtual_categories.dart';
import 'package:orbit_3d_flutter/providers/favorites_provider.dart';
import 'package:orbit_3d_flutter/providers/recently_watched_provider.dart';
import 'package:orbit_3d_flutter/features/favorites/widgets/favorite_toggle.dart';
import 'package:orbit_3d_flutter/features/favorites/widgets/recent_actions_dialog.dart';
import 'package:orbit_3d_flutter/services/user_friendly_error.dart';
import 'package:orbit_3d_flutter/services/tmdb_service.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';

class SeriesScreen extends ConsumerStatefulWidget {
  const SeriesScreen({super.key});

  @override
  ConsumerState<SeriesScreen> createState() => _SeriesScreenState();
}

class _SeriesScreenState extends ConsumerState<SeriesScreen> {
  String _selectedCategoryId = '';
  SortMode _selectedSortMode = SortMode.recentlyAdded;
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  CatalogPager<Series>? _pager;
  final Map<String, List<Series>> _pageCache = {};
  List<Series> _staleItems = const <Series>[];
  final ScrollController _dbScroll = ScrollController();
  String _dbSignature = '';
  String _dbCountsSignature = '';
  Map<String, int> _dbCounts = const {};
  int _dbTotal = 0;
  int _dbFavCount = 0;
  int _dbRecentCount = 0;
  Timer? _queryDebounce;
  Timer? _affinitySortDebounce;
  final Map<SeriesGenreQuery, String> _resolvedGenres = {};
  String _dbQuery = '';
  final PosterPrefetcher _prefetcher = PosterPrefetcher();
  Timer? _prefetchDebounce;
  ({
    String subKey,
    CatalogSort sort,
    Set<String> hidden,
    ContentFilter parental,
  })? _dbSyncArgs;

  @override
  void initState() {
    super.initState();
    _dbScroll.addListener(() {
      final p = _pager;
      if (p == null || !_dbScroll.hasClients) return;
      if (_dbScroll.position.extentAfter < 1200) p.loadMore();
    });
  }

  @override
  void dispose() {
    _queryDebounce?.cancel();
    _prefetchDebounce?.cancel();
    _prefetcher.cancel();
    _affinitySortDebounce?.cancel();
    _pager?.invalidate();
    _dbScroll.dispose();
    _searchController.dispose();
    super.dispose();
  }

  /// Précharge les jaquettes de la catégorie focalisée, puis de la suivante et
  /// de la précédente.
  List<String> _railIds = const [];
  Set<String> _forYouIds = const {};
  bool _hasAddedDates = true;
  String? _addedDatesKey;
  bool _initialWarmDone = false;

  /// Au démarrage : précharge les premières catégories avant le 1er choix.
  void _warmInitial() {
    if (_initialWarmDone || _railIds.length < 4) return;
    _initialWarmDone = true;
    _onRailFocused(_railIds[3], _railIds);
  }

  void _onRailFocused(String id, List<String> railIds) {
    _prefetchDebounce?.cancel();
    _prefetchDebounce = Timer(const Duration(milliseconds: 150), () async {
      final args = _dbSyncArgs;
      if (!mounted || args == null) return;
      final index = railIds.indexOf(id);
      final targets = <String>[
        id,
        if (index >= 0 && index + 1 < railIds.length) railIds[index + 1],
        if (index > 0) railIds[index - 1],
      ].where((c) => !isLocalCategory(c) && c != _selectedCategoryId);
      var first = true;
      for (final category in targets) {
        try {
          final items = await CatalogDb.instance.querySeries(
            args.subKey,
            filter: CatalogFilter(
              categoryId: category,
              hiddenCategories: args.hidden,
              hiddenContentIds: args.parental.hiddenContentIds,
              hideAdultContent: args.parental.hideAdultContent,
              hideViolentContent: args.parental.hideViolentContent,
            ),
            sort: args.sort,
            limit: 36,
            offset: 0,
          );
          if (!mounted) return;
          final urls = items.map((s) => s.coverUrl).where((u) => u.isNotEmpty);
          Map<String, String>? headers(String url) =>
              posterHeadersFor(ref, url);
          if (first) {
            _prefetcher.prefetch(urls, headersFor: headers);
            first = false;
          } else {
            _prefetcher.enqueue(urls, headersFor: headers);
          }
        } catch (_) {
          return;
        }
      }
    });
  }

  void _onGenreResolved(SeriesGenreQuery query, String genre) {
    if (_resolvedGenres[query] == genre) return;
    _resolvedGenres[query] = genre;
    if (_selectedSortMode != SortMode.affinity &&
        _selectedSortMode != SortMode.affinityAsc) {
      return;
    }
    _affinitySortDebounce ??= Timer(const Duration(milliseconds: 300), () {
      _affinitySortDebounce = null;
      if (mounted) setState(() {});
    });
  }

  String _realGenreOf(TmdbService tmdb, Series series) {
    final resolved = _resolvedGenres[SeriesGenreQuery(
      id: series.id,
      title: series.title,
      year: series.year,
      catalogGenre: series.genre,
    )];
    if (resolved != null) return resolved;
    return tmdb
            .peekTvLight(
              series.title,
              year: series.year > 0 ? series.year : null,
            )
            ?.genreNames ??
        '';
  }

  static CatalogSort? _dbSortFor(SortMode m) {
    switch (m) {
      case SortMode.nameAsc:
        return CatalogSort.title;
      case SortMode.nameDesc:
        return CatalogSort.titleDesc;
      case SortMode.ratingDesc:
        return CatalogSort.rating;
      case SortMode.ratingAsc:
        return CatalogSort.ratingAsc;
      case SortMode.yearDesc:
        return CatalogSort.year;
      case SortMode.yearAsc:
        return CatalogSort.yearAsc;
      case SortMode.recentlyAdded:
        return CatalogSort.recentlyAdded;
      case SortMode.recentlyAddedAsc:
        return CatalogSort.recentlyAddedAsc;
      default:
        return null;
    }
  }

  void _onQueryChanged(String value) {
    setState(() => _query = value);
    _queryDebounce?.cancel();
    _queryDebounce = Timer(const Duration(milliseconds: 200), () {
      if (mounted) setState(() => _dbQuery = _query);
    });
  }

  void _syncDb(
    String subKey,
    CatalogSort sort,
    Set<String> hidden,
    Set<String> favIds,
    Set<String> recentIds,
    ContentFilter parental,
    int revision,
  ) {
    _dbSyncArgs =
        (subKey: subKey, sort: sort, hidden: hidden, parental: parental);
    final special = isLocalCategory(_selectedCategoryId);
    final filter = CatalogFilter(
      categoryId: special ? '' : _selectedCategoryId,
      hiddenCategories: hidden,
      onlyIds: _selectedCategoryId == 'fav'
          ? favIds
          : _selectedCategoryId == 'recent'
              ? recentIds
              : _selectedCategoryId == kCatForYou
                  ? _forYouIds
                  : null,
      query: _dbQuery,
      hiddenContentIds: parental.hiddenContentIds,
      hideAdultContent: parental.hideAdultContent,
      hideViolentContent: parental.hideViolentContent,
    );
    final signature = '$subKey|$revision|${sort.name}|${filter.categoryId}|'
        '${filter.query}|${catalogSetSignature(filter.onlyIds)}|'
        '${catalogSetSignature(hidden)}|${catalogSetSignature(parental.hiddenContentIds)}|'
        '${parental.hideAdultContent}|${parental.hideViolentContent}';
    if (signature != _dbSignature) {
      _dbSignature = signature;
      final previous = _pager;
      if (previous != null && previous.loaded) {
        _staleItems = previous.firstPage();
      }
      previous?.invalidate();
      final pager = CatalogPager<Series>(
        maxItems: _selectedCategoryId == kCatNew ? 75 : null,
        diagnosticKind: 'series',
        fetch: (limit, offset) => CatalogDb.instance.querySeries(
          subKey,
          filter: filter,
          sort: sort,
          limit: limit,
          offset: offset,
        ),
        fetchAfter: (limit, last) => CatalogDb.instance.querySeries(
          subKey,
          filter: filter,
          sort: sort,
          limit: limit,
          after: last == null ? null : CatalogCursor.fromSeries(last),
        ),
        onChange: () {
          final p = _pager;
          if (p != null && p.loaded && _dbSignature == signature) {
            _pageCache.remove(signature);
            _pageCache[signature] = p.firstPage();
            while (_pageCache.length > 24) {
              _pageCache.remove(_pageCache.keys.first);
            }
          }
          if (p != null && p.loaded) _warmInitial();
          if (mounted) setState(() {});
        },
      );
      _pager = pager;
      if (_dbScroll.hasClients) _dbScroll.jumpTo(0);
      final cached = _pageCache[signature];
      if (cached != null) {
        pager.seed(cached);
        Future.microtask(() {
          if (mounted) setState(() {});
        });
      } else {
        Future.microtask(pager.reset);
      }
    }
    final countsSignature = '$subKey|$revision|${catalogSetSignature(hidden)}|'
        '${catalogSetSignature(favIds)}|${catalogSetSignature(recentIds)}|'
        '${catalogSetSignature(parental.hiddenContentIds)}|'
        '${parental.hideAdultContent}|${parental.hideViolentContent}';
    if (countsSignature != _dbCountsSignature) {
      _dbCountsSignature = countsSignature;
      unawaited(() async {
        final db = CatalogDb.instance;
        final counts = await db.categoryCounts(
          CatalogKind.series,
          subKey,
          filter: CatalogFilter(
            hiddenCategories: hidden,
            hiddenContentIds: parental.hiddenContentIds,
            hideAdultContent: parental.hideAdultContent,
            hideViolentContent: parental.hideViolentContent,
          ),
        );
        final total = counts.values.fold<int>(0, (a, b) => a + b);
        final fav = await db.count(
          CatalogKind.series,
          subKey,
          filter: CatalogFilter(
            hiddenCategories: hidden,
            onlyIds: favIds,
            hiddenContentIds: parental.hiddenContentIds,
            hideAdultContent: parental.hideAdultContent,
            hideViolentContent: parental.hideViolentContent,
          ),
        );
        final recent = await db.count(
          CatalogKind.series,
          subKey,
          filter: CatalogFilter(
            hiddenCategories: hidden,
            onlyIds: recentIds,
            hiddenContentIds: parental.hiddenContentIds,
            hideAdultContent: parental.hideAdultContent,
            hideViolentContent: parental.hideViolentContent,
          ),
        );
        if (!mounted || countsSignature != _dbCountsSignature) return;
        setState(() {
          _dbCounts = counts;
          _dbTotal = total;
          _dbFavCount = fav;
          _dbRecentCount = recent;
        });
      }());
    }
  }

  void _openSortDialog() {
    SortOptionsDialogTV.show(
      context,
      currentMode: _selectedSortMode,
      withAffinity: true,
      onSortSelected: (newMode) => setState(() => _selectedSortMode = newMode),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final categoriesAsync = ref.watch(seriesCategoriesProvider);
    final favoriteEntries = ref.watch(favoritesProvider);
    final recentEntries = ref.watch(recentlyWatchedProvider);
    // Contexte d'affinité matchmaking : alimente le badge sur chaque tuile.
    final affinity = ref.watch(profileAffinityScorerProvider);
    // Catégories masquées pour l'abonnement actif (persistées par abonnement).
    final hiddenCategories =
        ref.watch(vodCategoryFilterProvider).hiddenSeriesCategoryIds;
    final dbSort = _dbSortFor(_selectedSortMode);
    final parental = ref.watch(contentFilterProvider);
    final dbKeyAsync = ref.watch(catalogDbKeyProvider(CatalogKind.series));
    final dbKey = dbKeyAsync.value;
    if (dbSort != null && dbKey == null && dbKeyAsync.isLoading) {
      return Scaffold(
        appBar: _buildAppBar(context, l),
        body: CatalogPreviewLoading(
          kind: CatalogPreviewKind.series,
          message: l.catalogLoading,
        ),
      );
    }
    if (dbKey != null && dbSort != null) {
      if (_addedDatesKey != dbKey) {
        _addedDatesKey = dbKey;
        CatalogDb.instance.hasAddedDates(CatalogKind.series, dbKey).then((ok) {
          if (mounted && _addedDatesKey == dbKey && ok != _hasAddedDates) {
            setState(() => _hasAddedDates = ok);
          }
        });
      }
      final forYouProfile = ref.watch(currentProfileProvider);
      if (forYouProfile != null &&
          (_selectedCategoryId == kCatForYou || _initialWarmDone)) {
        final cacheKey = '${forYouProfile.id}|series';
        final recos =
            ref.watch(matchmakingTabProvider(forYouProfile.id)).value?.series;
        if (recos != null) {
          storeForYouIds(cacheKey, {for (final r in recos) r.reco.id});
        } else {
          primeForYouCache(cacheKey, () {
            if (mounted) setState(() {});
          });
        }
        _forYouIds = forYouMemoryCache[cacheKey] ?? const {};
      } else {
        _forYouIds = const {};
      }
      final favIds = favoriteEntries.values
          .where((e) => e.type == ContentType.series)
          .map((e) => e.id)
          .toSet();
      final recentIds = recentEntries.values
          .where((e) => e.type == ContentType.series)
          .map((e) => e.id)
          .toSet();
      final effectiveSort = _selectedCategoryId == kCatNew
          ? (_hasAddedDates ? CatalogSort.recentlyAdded : CatalogSort.year)
          : dbSort;
      _syncDb(
        dbKey,
        effectiveSort,
        hiddenCategories,
        favIds,
        recentIds,
        parental,
        ref.watch(catalogDbRevisionProvider),
      );
      final serverCategories = (categoriesAsync.value ?? <MediaCategory>[])
          .where((c) => !hiddenCategories.contains(c.id))
          .toList(growable: false);
      final rail = <MediaCategory>[
        MediaCategory(id: '', name: l.catalogAll, count: _dbTotal),
        MediaCategory(id: 'fav', name: l.favorites, count: _dbFavCount),
        MediaCategory(
          id: 'recent',
          name: l.recentlyWatched,
          count: _dbRecentCount,
        ),
        MediaCategory(id: kCatNew, name: l.catalogNewReleases),
        MediaCategory(id: kCatForYou, name: l.forYou, count: _forYouIds.length),
        ...serverCategories
            .where((c) => c.id.isNotEmpty && (_dbCounts[c.id] ?? 0) > 0)
            .map((c) => c.copyWith(count: _dbCounts[c.id] ?? 0)),
      ];
      _railIds = [for (final c in rail) c.id];
      if (!_initialWarmDone && (_pager?.loaded ?? false)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _warmInitial();
        });
      }
      return Scaffold(
        appBar: _buildAppBar(context, l),
        body: TvSafeArea(
          minimum: EdgeInsets.zero,
          child: _layout(
            context,
            l,
            rail,
            List<Series>.unmodifiable(
              (_pager?.loaded ?? false) ? _pager!.items : _staleItems,
            ),
            affinity,
            scrollController: _dbScroll,
            listLoading: !(_pager?.loaded ?? false),
          ),
        ),
      );
    }
    _pager?.invalidate();
    _pager = null;
    _dbSignature = '';
    _dbCountsSignature = '';
    return Scaffold(
      appBar: _buildAppBar(context, l),
      body: TvSafeArea(
        minimum: EdgeInsets.zero,
        child: ref.watch(seriesProvider).when(
              data: (seriesList) {
                if (seriesList.isEmpty) {
                  return EmptyState(
                    icon: Icons.tv,
                    title: l.noSeriesAvailable,
                    message: l.catalogNoSeries,
                  );
                }
                final serverCategories =
                    (categoriesAsync.value ?? <MediaCategory>[])
                        .where((c) => !hiddenCategories.contains(c.id))
                        .toList(growable: false);
                // Liste filtrée par catégories masquées. Nommée différemment de
                // `visibleSeries` (plus bas) qui ne fait que réordonner le tri.
                final categoryVisibleSeries = hiddenCategories.isEmpty
                    ? seriesList
                    : seriesList
                        .where((s) => !hiddenCategories.contains(s.categoryId))
                        .toList(growable: false);
                final categories = _withRealCounts(
                  serverCategories,
                  categoryVisibleSeries.map((s) => s.categoryId),
                );
                final seriesFavIds = favoriteEntries.values
                    .where((e) => e.type == ContentType.series)
                    .map((e) => e.id)
                    .toSet();
                final seriesRecentIds = recentEntries.values
                    .where((e) => e.type == ContentType.series)
                    .map((e) => e.id)
                    .toSet();
                final railCategories = <MediaCategory>[
                  MediaCategory(
                    id: '',
                    name: l.catalogAll,
                    count: categoryVisibleSeries.length,
                  ),
                  MediaCategory(
                    id: 'fav',
                    name: l.favorites,
                    count: categoryVisibleSeries
                        .where((s) => seriesFavIds.contains(s.id))
                        .length,
                  ),
                  MediaCategory(
                    id: 'recent',
                    name: l.recentlyWatched,
                    count: categoryVisibleSeries
                        .where((s) => seriesRecentIds.contains(s.id))
                        .length,
                  ),
                  ...categories,
                ];
                final q = _query.trim().toLowerCase();
                final List<Series> filteredSeries;
                if (_selectedCategoryId == 'fav') {
                  final favIds = favoriteEntries.values
                      .where((e) => e.type == ContentType.series)
                      .map((e) => e.id)
                      .toSet();
                  filteredSeries = categoryVisibleSeries
                      .where((s) => favIds.contains(s.id))
                      .toList();
                } else if (_selectedCategoryId == 'recent') {
                  final recentIds = recentEntries.values
                      .where((e) => e.type == ContentType.series)
                      .map((e) => e.id)
                      .toSet();
                  filteredSeries = categoryVisibleSeries
                      .where((s) => recentIds.contains(s.id))
                      .toList();
                } else if (_selectedCategoryId.isEmpty) {
                  filteredSeries = categoryVisibleSeries;
                } else {
                  filteredSeries = categoryVisibleSeries
                      .where((s) => s.categoryId == _selectedCategoryId)
                      .toList();
                }
                final queryFiltered = q.isEmpty
                    ? filteredSeries
                    : filteredSeries
                        .where(
                          (s) =>
                              s.title.toLowerCase().contains(q) ||
                              s.genre.toLowerCase().contains(q),
                        )
                        .toList();
                final List<Series> visibleSeries;
                if (_selectedSortMode == SortMode.affinity ||
                    _selectedSortMode == SortMode.affinityAsc) {
                  // Tri par affinité : réutilise la logique corrective du matchmaking
                  // (ProfileAffinityScorer → profileAffinityWithSignals). Le genre réel
                  // TMDB est lu **sans réseau** dans le cache Hive partagé (même source
                  // que le badge de tuile, écrit par `searchTvLight`) ; faute de cache,
                  // on part du genre catalogue, que la formule corrige déjà via ses
                  // alias canoniques (« Horreur, Mystère, … »). Sans profil,
                  // aucun badge n'est affiché.
                  final scorer = ref.read(profileAffinityScorerProvider);
                  if (scorer == null) {
                    visibleSeries = queryFiltered;
                  } else {
                    final tmdb = ref.read(tmdbAffinityServiceProvider);
                    final descending =
                        _selectedSortMode != SortMode.affinityAsc;
                    visibleSeries = sortByAffinityDesc(
                      queryFiltered,
                      descending: descending,
                      score: (s) {
                        final realGenre = scorer.favoriteGenres.isEmpty
                            ? ''
                            : _realGenreOf(tmdb, s);
                        final scoring =
                            realGenre.isNotEmpty ? s.withGenre(realGenre) : s;
                        return scorer.percentForSeries(scoring).toDouble();
                      },
                      quality: (s) => scorer.qualityFor(
                        Recommendation(
                          kind: RecommendationKind.series,
                          series: s,
                        ),
                        cached: tmdb.peekTvLight(
                          s.title,
                          year: s.year > 0 ? s.year : null,
                        ),
                      ),
                      title: (s) => s.title,
                    );
                  }
                } else {
                  final libraryManager = ref.read(mediaLibraryManagerProvider);
                  final mediaItems = queryFiltered
                      .map(
                        (s) => MediaItem(
                          id: s.id,
                          title: s.title,
                          streamUrl: '', // Series n'ont pas de streamUrl direct
                          posterUrl: s.coverUrl,
                          categoryId: s.categoryId,
                          rating: s.rating,
                          releaseYear: s.year,
                          durationMinutes: 0,
                          addedDate: s.catalogSortDate,
                        ),
                      )
                      .toList();
                  final sortedItems =
                      libraryManager.applySort(mediaItems, _selectedSortMode);
                  final seriesById = <String, Series>{
                    for (final s in queryFiltered)
                      if (s.id.isNotEmpty) s.id: s,
                  };
                  visibleSeries = sortedItems.map<Series>((item) {
                    return seriesById[item.id] ??
                        queryFiltered.firstWhere(
                          (s) => s.id == item.id,
                          orElse: () => queryFiltered.first,
                        );
                  }).toList();
                }
                return _layout(
                  context,
                  l,
                  railCategories,
                  visibleSeries,
                  affinity,
                );
              },
              loading: () => CatalogPreviewLoading(
                kind: CatalogPreviewKind.series,
                message: l.catalogLoading,
              ),
              error: (err, _) => ErrorState(
                icon: Icons.tv,
                title: l.seriesUnavailable,
                message: userFriendlyError(err),
                onRetry: () => ref.invalidate(seriesProvider),
              ),
            ),
      ),
    );
  }

  AppBar _buildAppBar(BuildContext context, AppLocalizations l) => AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/home');
            }
          },
        ),
        centerTitle: false,
        title: OrbitAppBarTitle(
          l.series,
          trailing: Row(
            children: [
              Expanded(
                child: DpadSearchField(
                  controller: _searchController,
                  hint: l.catalogSearchSeries,
                  onChanged: _onQueryChanged,
                ),
              ),
              const SizedBox(width: 4),
              SortToolbarButtons(
                mode: _selectedSortMode,
                onChanged: (mode) => setState(() => _selectedSortMode = mode),
              ),
              IconButton(
                tooltip: l.catalogSort,
                style: catalogToolbarIconStyle(context),
                icon: const Icon(Icons.sort),
                onPressed: _openSortDialog,
              ),
            ],
          ),
        ),
      );

  Widget _layout(
    BuildContext context,
    AppLocalizations l,
    List<MediaCategory> railCategories,
    List<Series> visibleSeries,
    ProfileAffinityScorer? affinity, {
    ScrollController? scrollController,
    bool listLoading = false,
  }) {
    final subscriptionId = ref.watch(activeSubscriptionProvider)?.id;
    if (visibleSeries.isNotEmpty &&
        _selectedCategoryId.isEmpty &&
        _searchController.text.isEmpty &&
        !listLoading) {
      saveCatalogPreview(ref, CatalogPreviewKind.series, [
        for (final s in visibleSeries.take(CatalogPreviewCache.maxItems))
          CatalogPreviewItem(id: s.id, title: s.title, imageUrl: s.coverUrl),
      ]);
    }
    final changes = subscriptionId == null
        ? const CategoryChanges()
        : ref
                .watch(
                  categoryIncreasesProvider(
                    (
                      subscriptionId: subscriptionId,
                      catalog: CategoryCatalog.series,
                    ),
                  ),
                )
                .value ??
            const CategoryChanges();
    final tmdb = affinity == null || affinity.favoriteGenres.isEmpty
        ? null
        : ref.read(tmdbAffinityServiceProvider);
    final isAffinitySort = _selectedSortMode == SortMode.affinity ||
        _selectedSortMode == SortMode.affinityAsc;
    final indexById = isAffinitySort
        ? <String, int>{
            for (var i = 0; i < visibleSeries.length; i++)
              visibleSeries[i].id: i,
          }
        : null;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CategoriesRail(
          categories: railCategories,
          increasedCounts: {
            ...changes.categories,
            if (changes.newIds.isNotEmpty)
              kCatNew: (total: 0, added: math.min(changes.newIds.length, 75)),
          },
          selectedId: _selectedCategoryId,
          focusSelectedOnMount: ref.read(tvModeNotifierProvider).enabled,
          onSelected: (id) => setState(() => _selectedCategoryId = id),
          onFocused: _dbSyncArgs == null
              ? null
              : (id) => _onRailFocused(
                    id,
                    [for (final c in railCategories) c.id],
                  ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: visibleSeries.isEmpty && listLoading
                    ? (_selectedCategoryId.isEmpty
                        ? CatalogPreviewLoading(
                            kind: CatalogPreviewKind.series,
                            message: l.catalogLoading,
                          )
                        : const Center(child: OrbitDelayedLoadingIndicator()))
                    : visibleSeries.isEmpty
                        ? EmptyState(
                            icon: Icons.tv,
                            title: _selectedCategoryId == 'fav'
                                ? l.noFavoriteSeries
                                : _selectedCategoryId == 'recent'
                                    ? l.catalogNoRecentSeries
                                    : l.catalogNoResults,
                            message: _selectedCategoryId == 'fav'
                                ? l.catalogSeriesFavoriteHint
                                : _selectedCategoryId == 'recent'
                                    ? l.catalogRecentSeriesHint
                                    : l.catalogSeriesSearchEmpty,
                          )
                        : PosterWarmupGate(
                            warmKey:
                                'series|${ref.read(activeSubscriptionProvider)?.id}|$_selectedCategoryId',
                            urls: [for (final s in visibleSeries) s.coverUrl],
                            headersFor: (url) => posterHeadersFor(ref, url),
                            child: DirectionalFocusBoundary(
                            lockedAxis: Axis.vertical,
                            child: CustomScrollView(
                              cacheExtent: 900,
                              controller: scrollController,
                              slivers: [
                                SliverPadding(
                                  padding:
                                      const EdgeInsets.fromLTRB(16, 8, 16, 16),
                                  sliver: SliverGrid(
                                    gridDelegate: mediaCardGridDelegate(
                                      context,
                                      childAspectRatio: 0.62,
                                    ),
                                    delegate: SliverChildBuilderDelegate(
                                      (context, index) {
                                        final series = visibleSeries[index];
                                        void onOpen() {
                                          context.push(
                                            '/series/detail?id=${Uri.encodeComponent(series.id)}'
                                            '&title=${Uri.encodeComponent(series.title)}',
                                          );
                                        }

                                        void onLongPress() {
                                          if (_selectedCategoryId == 'recent') {
                                            showRecentActions(
                                              context,
                                              ref,
                                              FavoriteEntry(
                                                type: ContentType.series,
                                                id: series.id,
                                                title: series.title,
                                                posterUrl: series.coverUrl,
                                                subtitle: series.year > 0
                                                    ? '${series.year}'
                                                    : series.genre,
                                              ),
                                            );
                                            return;
                                          }
                                          final notifier = ref
                                              .read(favoritesProvider.notifier);
                                          final wasFavorite =
                                              notifier.isFavorite(
                                            ContentType.series,
                                            series.id,
                                          );
                                          notifier.toggle(
                                            FavoriteEntry(
                                              type: ContentType.series,
                                              id: series.id,
                                              title: series.title,
                                              posterUrl: series.coverUrl,
                                              subtitle: series.year > 0
                                                  ? '${series.year}'
                                                  : series.genre,
                                            ),
                                          );
                                          ScaffoldMessenger.of(context)
                                            ..hideCurrentSnackBar()
                                            ..showSnackBar(
                                              SnackBar(
                                                content: Text(
                                                  wasFavorite
                                                      ? l.removedFromFavorites(
                                                          series.title,
                                                        )
                                                      : l.addedToFavorites(
                                                          series.title,
                                                        ),
                                                ),
                                                duration: const Duration(
                                                  milliseconds: 1500,
                                                ),
                                              ),
                                            );
                                        }

                                        return _SeriesTile(
                                          key: isAffinitySort ||
                                                  scrollController != null
                                              ? ValueKey(series.id)
                                              : null,
                                          series: series,
                                          highlightTitle: changes.newIds
                                              .contains(series.id),
                                          affinity: affinity,
                                          cachedGenre: tmdb == null
                                              ? ''
                                              : _realGenreOf(tmdb, series),
                                          onGenreResolved: _onGenreResolved,
                                          onOpen: onOpen,
                                          onLongPress: onLongPress,
                                          isRecentCategory:
                                              _selectedCategoryId == 'recent',
                                        );
                                      },
                                      childCount: visibleSeries.length,
                                      findChildIndexCallback: indexById == null
                                          ? null
                                          : (key) => key is ValueKey<String>
                                              ? indexById[key.value]
                                              : null,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  static List<MediaCategory> _withRealCounts(
    List<MediaCategory> serverCategories,
    Iterable<String> itemCategoryIds,
  ) {
    final counts = <String, int>{};
    for (final id in itemCategoryIds) {
      if (id.isNotEmpty) counts[id] = (counts[id] ?? 0) + 1;
    }
    return serverCategories
        .where((c) => c.id.isNotEmpty && (counts[c.id] ?? 0) > 0)
        .map((c) => c.copyWith(count: counts[c.id] ?? 0))
        .toList();
  }
}

/// Tuile de la grille Séries, extraite pour observer proprement
/// [seriesRealGenreProvider].
///
/// Même logique que `_VodTile` : `get_series` ne porte pas le genre réel
/// (Xtream y met le nom de catégorie), donc une série sans genre catalogué ne
/// matcherait aucun genre favori et retomberait au seul bonus de note. On
/// résout le genre TMDB (TV) à la demande — une requête `searchTvLight`,
/// mise en cache Hive 24 h.
class _SeriesTile extends ConsumerWidget {
  const _SeriesTile({
    super.key,
    required this.series,
    required this.affinity,
    required this.onOpen,
    required this.onLongPress,
    required this.isRecentCategory,
    required this.highlightTitle,
    required this.cachedGenre,
    required this.onGenreResolved,
  });

  final Series series;
  final ProfileAffinityScorer? affinity;
  final VoidCallback onOpen;
  final VoidCallback onLongPress;
  final bool isRecentCategory;
  final bool highlightTitle;
  final String cachedGenre;
  final void Function(SeriesGenreQuery, String) onGenreResolved;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final query = SeriesGenreQuery(
      id: series.id,
      title: series.title,
      year: series.year,
      catalogGenre: series.genre,
    );
    final genreProvider = seriesRealGenreProvider(query);
    ref.listen(genreProvider, (previous, next) {
      final genre = next.value;
      if (genre != null) onGenreResolved(query, genre);
    });
    final realGenre = ref.watch(genreProvider).value ??
        (cachedGenre.isNotEmpty ? cachedGenre : null);
    final scoringSeries = (realGenre != null && realGenre != series.genre)
        ? Series(
            id: series.id,
            title: series.title,
            description: series.description,
            coverUrl: series.coverUrl,
            year: series.year,
            genre: realGenre,
            director: series.director,
            rating: series.rating,
            pegi: series.pegi,
            episodes: series.episodes,
            categoryId: series.categoryId,
            addedDate: series.addedDate,
          )
        : series;

    return TvFocus(
      onActivate: onOpen,
      onLongPress: isRecentCategory ? onLongPress : null,
      child: MediaCard(
        titleOverlay: true,
        ratingAboveAffinity: true,
        title: series.title,
        highlightTitle: highlightTitle,
        posterUrl: series.coverUrl,
        year: series.year,
        // Catégorie retirée de la tuile (comme sur les chaînes) :
        // l'année et la note suffisent, la ligne reste lisible.
        genre: '',
        rating: series.rating,
        ageLabel: series.pegiLabel,
        fallbackIcon: Icons.tv,
        // `contain` : l'affiche ne déborde plus de la tuile.
        posterFit: BoxFit.contain,
        posterPadding: const EdgeInsets.all(6),
        // Affinité personnelle du profil courant (module matchmaking).
        matchPercent: affinity?.percentForSeries(scoringSeries),
        favoriteOverlay: FavoriteToggle.overlay(
          entry: FavoriteEntry(
            type: ContentType.series,
            id: series.id,
            title: series.title,
            posterUrl: series.coverUrl,
            subtitle: series.year > 0 ? '${series.year}' : series.genre,
          ),
        ),
        focusable: false,
        showYear: false,
        titleFontSize: 11,
        onTap: onOpen,
        onLongPress: onLongPress,
        isNew: series.isNew,
      ),
    );
  }
}

/// Champ de recherche large, avec police lisible pour la TV.
