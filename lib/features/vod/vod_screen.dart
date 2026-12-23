import 'dart:math' as math;
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:orbit_3d_flutter/core/widgets/directional_focus_boundary.dart';
import 'package:orbit_3d_flutter/core/widgets/poster_warmup_gate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:orbit_3d_flutter/core/utils/app_log.dart';
import 'package:orbit_3d_flutter/core/utils/catalog_search_controller.dart';
import 'package:orbit_3d_flutter/core/utils/focus_dwell_warmer.dart';
import 'package:orbit_3d_flutter/core/utils/poster_prefetcher.dart';
import 'package:orbit_3d_flutter/core/utils/startup_trace.dart';
import 'package:orbit_3d_flutter/core/widgets/catalog_search_suggestions.dart';
import 'package:orbit_3d_flutter/core/widgets/dpad_search_field.dart';
import 'package:orbit_3d_flutter/core/widgets/orbit_cached_image.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_focus.dart';
import 'package:orbit_3d_flutter/core/widgets/widgets.dart';
import 'package:orbit_3d_flutter/core/widgets/catalog_preview_grid.dart';
import 'package:orbit_3d_flutter/services/catalog_preview_cache.dart';
import 'package:orbit_3d_flutter/core/services/media_library_manager.dart';
import 'package:orbit_3d_flutter/core/services/affinity_sorter.dart';
import 'package:orbit_3d_flutter/features/settings/widgets/sort_options_dialog.dart';
import 'package:orbit_3d_flutter/features/settings/widgets/sort_toolbar_buttons.dart';
import 'package:orbit_3d_flutter/features/vod/vod_catalog_pipeline.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';
import 'package:orbit_3d_flutter/models/category.dart';
import 'package:orbit_3d_flutter/models/favorite_entry.dart';
import 'package:orbit_3d_flutter/models/movie.dart';
import 'package:orbit_3d_flutter/models/recommendation.dart';
import 'package:orbit_3d_flutter/models/subscription.dart';
import 'package:orbit_3d_flutter/models/tmdb_rank_entry.dart';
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
part 'vod_screen_tiles.dart';

class VodScreen extends ConsumerStatefulWidget {
  const VodScreen({super.key});

  /// Désactive le préchauffage des fiches films dans les tests (il lit les
  /// services TMDB, qui ouvrent une boîte Hive).
  @visibleForTesting
  static bool detailWarmEnabled = true;

  @override
  ConsumerState<VodScreen> createState() => _VodScreenState();
}

class _VodScreenState extends ConsumerState<VodScreen> {
  String _selectedCategoryId = '';
  SortMode _selectedSortMode = SortMode.recentlyAdded;

  /// Recherche : saisie, requête appliquée au catalogue, titres proposés.
  late final CatalogSearchController _search =
      CatalogSearchController(fetchSuggestions: _fetchSuggestions);
  final FocusNode _searchFocus = FocusNode(debugLabel: 'FilmsSearch');

  CatalogPager<Movie>? _pager;
  final Map<String, List<Movie>> _pageCache = {};
  List<Movie> _staleItems = const <Movie>[];
  final ScrollController _dbScroll = ScrollController();
  String _dbSignature = '';
  String _dbCountsSignature = '';
  Map<String, int> _dbCounts = const {};
  int _dbTotal = 0;
  int _dbFavCount = 0;
  int _dbRecentCount = 0;
  Timer? _affinitySortDebounce;
  int _affinityGenreRevision = 0;
  final Map<MovieGenreQuery, String> _resolvedGenres = {};
  final PosterPrefetcher _prefetcher = PosterPrefetcher();
  late final FocusDwellWarmer<Movie> _detailWarmer =
      FocusDwellWarmer<Movie>(warm: _warmMovieDetail);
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
    _search.addListener(_onSearchChanged);
    WidgetsBinding.instance
        .addPostFrameCallback((_) => StartupTrace.mark('vod_first_frame'));
    _dbScroll.addListener(() {
      final p = _pager;
      if (p == null || !_dbScroll.hasClients) return;
      if (_dbScroll.position.extentAfter < 1200) p.loadMore();
    });
  }

  @override
  void dispose() {
    _search
      ..removeListener(_onSearchChanged)
      ..dispose();
    _searchFocus.dispose();
    _prefetchDebounce?.cancel();
    _prefetcher.cancel();
    _detailWarmer.dispose();
    _affinitySortDebounce?.cancel();
    _pager?.invalidate();
    _dbScroll.dispose();
    super.dispose();
  }

  Map<String, String>? _posterHeaders(String url) => posterHeadersFor(ref, url);

  /// Charge la fiche du film resté sélectionné (elle reste 5 min en mémoire,
  /// l'écran de détail s'ouvre donc instantanément) et précharge les photos
  /// des premiers acteurs.
  Future<void> _warmMovieDetail(Movie movie) async {
    if (!mounted || !VodScreen.detailWarmEnabled) return;
    final subscription = ref.listenManual(movieDetailProvider(movie), (_, __) {});
    try {
      final detail = await ref
          .read(movieDetailProvider(movie).future)
          .timeout(const Duration(seconds: 10));
      if (!mounted) return;
      _prefetcher.enqueue(
        detail.cast.take(12).map((a) => a.profileUrl).where((u) => u.isNotEmpty),
        headersFor: _posterHeaders,
      );
    } finally {
      subscription.close();
    }
  }

  int _warmGeneration = 0;

  /// Résout à l'avance les affiches TMDB des 15 premiers films : la recherche
  /// est mise en cache, et l'image rejoint la file de préchargement.
  Future<void> _warmTmdb(List<Movie> movies, int generation) async {
    final tmdb = ref.read(tmdbServiceProvider);
    if (!tmdb.hasApiKey) return;
    for (final m in movies) {
      if (!mounted || generation != _warmGeneration) return;
      if (m.title.trim().isEmpty) continue;
      try {
        final entry = await tmdb.searchMovieLight(
          m.title,
          year: m.year > 0 ? m.year : null,
        );
        if (!mounted || generation != _warmGeneration) return;
        final url = entry?.posterUrl ?? '';
        if (url.isNotEmpty) _prefetcher.enqueue([url]);
      } catch (_) {
        return;
      }
    }
  }

  /// Précharge les jaquettes de la catégorie focalisée, puis de la suivante et
  /// de la précédente (navigation dans les deux sens).
  List<String> _railIds = const [];
  Set<String> _forYouIds = const {};
  bool _hasAddedDates = true;
  String? _addedDatesKey;
  bool _initialWarmDone = false;

  /// Au démarrage : précharge les premières catégories avant le 1er choix.
  void _warmInitial() {
    final first = _railIds.indexWhere((c) => !isLocalCategory(c) && c.isNotEmpty);
    if (_initialWarmDone || first < 0) return;
    _initialWarmDone = true;
    StartupTrace.mark('vod_warm_initial');
    _onRailFocused(_railIds[first], _railIds);
  }

  void _onRailFocused(String id, List<String> railIds) {
    _prefetchDebounce?.cancel();
    final generation = ++_warmGeneration;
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
          final items = await CatalogDb.instance.queryMovies(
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
          final urls = items.map((m) => m.posterUrl).where((u) => u.isNotEmpty);
          final decodeWidth = mediaCardPosterDecodeWidth(context);
          if (first) {
            _prefetcher.prefetch(
              urls,
              headersFor: _posterHeaders,
              decodeWidth: decodeWidth,
            );
            first = false;
          } else {
            _prefetcher.enqueue(
              urls,
              headersFor: _posterHeaders,
              decodeWidth: decodeWidth,
            );
          }
          unawaited(_warmTmdb(items.take(15).toList(), generation));
        } catch (_) {
          return;
        }
      }
    });
  }

  void _onGenreResolved(MovieGenreQuery query, String genre) {
    if (_resolvedGenres[query] == genre) return;
    _resolvedGenres[query] = genre;
    if (_selectedSortMode != SortMode.affinity &&
        _selectedSortMode != SortMode.affinityAsc) {
      return;
    }
    _affinitySortDebounce ??= Timer(const Duration(milliseconds: 300), () {
      _affinitySortDebounce = null;
      if (mounted) setState(() => _affinityGenreRevision++);
    });
  }

  /// Tri SQL équivalent, ou `null` quand le mode exige le chemin mémoire
  /// (affinité, reprise, durée).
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

  void _onSearchChanged() {
    if (mounted) setState(() {});
  }

  /// Titres candidats pour la liste de propositions : les mieux notés parmi les
  /// films qui contiennent la saisie (lecture par l'index de recherche).
  Future<List<String>> _fetchSuggestions(String query) async {
    final args = _dbSyncArgs;
    if (args == null) return const [];
    final movies = await CatalogDb.instance.queryMovies(
      args.subKey,
      filter: CatalogFilter(
        hiddenCategories: args.hidden,
        query: query,
        hiddenContentIds: args.parental.hiddenContentIds,
        hideAdultContent: args.parental.hideAdultContent,
        hideViolentContent: args.parental.hideViolentContent,
      ),
      sort: CatalogSort.rating,
      limit: 40,
      offset: 0,
    );
    return [for (final m in movies) m.title];
  }

  /// La recherche a servi (fiche ouverte puis fermée, catégorie choisie,
  /// nouvelle saisie) : les mots-clés repartent à zéro.
  void _clearSearchAfterUse() {
    if (mounted && (_search.hasText || _search.applied.isNotEmpty)) {
      _search.clear();
    }
  }

  void _onSearchEditStart() {
    CatalogDb.instance.prepareSearch();
    // À la télécommande, corriger un mot-clé est pénible : ouvrir la recherche
    // repart d'un champ vide.
    if (ref.read(tvModeNotifierProvider).enabled) _clearSearchAfterUse();
  }

  void _onSearchDown() {
    if (!_search.focusSuggestions()) {
      FocusManager.instance.primaryFocus?.focusInDirection(TraversalDirection.down);
    }
  }

  CatalogFilter _dbFilter(
    Set<String> hidden,
    Set<String> favIds,
    Set<String> recentIds,
    ContentFilter parental,
  ) {
    return CatalogFilter(
      categoryId: isLocalCategory(_selectedCategoryId) ? '' : _selectedCategoryId,
      hiddenCategories: hidden,
      onlyIds: _selectedCategoryId == 'fav'
          ? favIds
          : _selectedCategoryId == 'recent'
              ? recentIds
              : _selectedCategoryId == kCatForYou
                  ? _forYouIds
                  : null,
      query: _search.applied,
      hiddenContentIds: parental.hiddenContentIds,
      hideAdultContent: parental.hideAdultContent,
      hideViolentContent: parental.hideViolentContent,
    );
  }

  /// Prépare pager et compteurs pour l'état courant ; ne fait rien si la
  /// signature (abonnement, filtre, tri, révision) n'a pas changé.
  void _syncDb(
    String subKey,
    CatalogSort sort,
    CatalogFilter filter,
    Set<String> hidden,
    Set<String> favIds,
    Set<String> recentIds,
    ContentFilter parental,
    int revision, {
    bool loadAll = false,
  }) {
    _dbSyncArgs =
        (subKey: subKey, sort: sort, hidden: hidden, parental: parental);
    final signature = '$subKey|$revision|${sort.name}|$loadAll|${filter.categoryId}|'
        '$_selectedCategoryId|'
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
      final pager = CatalogPager<Movie>(
        // Tri en mémoire : tout l'ensemble (200 « Pour vous », 75 nouveautés…)
        // doit être chargé avant d'être trié.
        pageSize: loadAll ? 1000 : 72,
        maxItems: _selectedCategoryId == kCatNew ? 75 : null,
        diagnosticKind: 'vod',
        fetch: (limit, offset) => CatalogDb.instance.queryMovies(
          subKey,
          filter: filter,
          sort: sort,
          limit: limit,
          offset: offset,
        ),
        fetchAfter: (limit, last) => CatalogDb.instance.queryMovies(
          subKey,
          filter: filter,
          sort: sort,
          limit: limit,
          after: last == null ? null : CatalogCursor.fromMovie(last),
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
      final firstPage = _pager?.firstPageReady;
      unawaited(() async {
        // Après la première page : les comptages parcourent tout le catalogue
        // et la connexion SQLite est unique (voir CatalogPager.firstPageReady).
        if (firstPage != null) {
          await firstPage.timeout(const Duration(seconds: 8), onTimeout: () {});
          if (!mounted || countsSignature != _dbCountsSignature) return;
        }
        final db = CatalogDb.instance;
        final counts = await db.categoryCounts(
          CatalogKind.vod,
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
          CatalogKind.vod,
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
          CatalogKind.vod,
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

  /// Pipeline catalogue mémoïsé.
  ///
  /// Le catalogue fait ~100 000 entrées. Tout ce travail tournait dans
  /// uild(), donc à chaque frappe au clavier (setState(_query)) :
  /// refiltrage par catégorie sur 100 000 films, 	oLowerCase() sur le titre ET
  /// le genre de chaque film (~200 000 allocations), une allocation de
  /// MediaItem par film filtré, puis un tri, une Map id'film et un map-back
  /// vers Movie. GridView.builder était bien virtualise, mais ce travail en
  /// amont annulait tout le benefice.
  ///
  /// La logique est extraite et testee dans VodCatalogPipeline.
  late final VodCatalogPipeline _pipeline = VodCatalogPipeline(
    sorter: (movies, mode) => _sortAndMapBack(movies, mode),
  );

  /// Tri des films puis retour aux Movie d'origine.
  List<Movie> _sortAndMapBack(List<Movie> source, String mode) {
    // Mode Affinité : on court-circuite le passage par MediaItem/applySort et on
    // trie directement les Movie par score matchmaking du profil courant.
    if (mode.startsWith('affinity')) {
      return _sortByAffinity(source);
    }
    final libraryManager = ref.read(mediaLibraryManagerProvider);
    final mediaItems = source
        .map(
          (m) => MediaItem(
            id: m.id,
            title: m.title,
            streamUrl: m.streamUrl,
            posterUrl: m.posterUrl,
            categoryId: m.categoryId,
            rating: m.rating,
            releaseYear: m.year,
            durationMinutes: 0, // Movie model doesn't have duration
            // Date d'ajout reelle du panel (champ Xtream dded) : avec
            // DateTime.now() tous les films avaient la meme date et le tri
            // « recemment ajoute » revenait a l'ordre de la liste source.
            addedDate: m.addedDate,
          ),
        )
        .toList();
    final sortedItems =
        libraryManager.applySort(mediaItems, _sortModeFrom(mode));
    // Index direct au lieu d'une Map de N entrees suivie d'un irstWhere
    // de repli : la Map etait reconstruite a chaque build puis reparcourue.
    final byId = <String, Movie>{
      for (final m in source)
        if (m.id.isNotEmpty) m.id: m,
    };
    final result = <Movie>[];
    for (final item in sortedItems) {
      final movie = byId[item.id];
      if (movie != null) {
        result.add(movie);
      } else if (source.isNotEmpty) {
        // Repli historique : un item trie sans film correspondant retombait
        // sur le premier film de la liste.
        result.add(source.first);
      }
    }
    return result;
  }

  /// Trie les films par affinité matchmaking (décroissante par défaut, ou
  /// croissante pour [SortMode.affinityAsc]).
  ///
  /// Réutilise la MÊME logique corrective que la tuile (badge) et l'onglet
  /// Matchmaking : `ProfileAffinityScorer` (formule `profileAffinityWithSignals`)
  /// sur le **vrai genre TMDB** quand il est connu, sinon le genre catalogue —
  /// que la formule corrige déjà via ses alias canoniques (« Horreur, Mystère,
  /// … »).
  ///
  /// Sans profil, aucune affinité n'est affichée.
  List<Movie> _sortByAffinity(List<Movie> source) {
    final scorer = ref.read(profileAffinityScorerProvider);
    if (scorer == null) return source;
    final enrichments = ref.read(vodGridEnrichmentsProvider).value ??
        const <String, TmdbRankEntry>{};
    // Lecture ONCE du service (et non par film) : le peek sur 100 000 films ne
    // doit pas refaire 100 000 lectures de provider.
    final tmdb = ref.read(tmdbAffinityServiceProvider);
    // Sens : « Affinité » = décroissant (les plus affins d'abord),
    // « Affinité (croissant) » = les moins affins d'abord.
    final descending = _selectedSortMode != SortMode.affinityAsc;
    return sortByAffinityDesc(
      source,
      descending: descending,
      score: (m) {
        final realGenre = scorer.favoriteGenres.isEmpty
            ? ''
            : _realGenreOf(tmdb, m, enrichments);
        final scoring = realGenre.isNotEmpty ? m.copyWith(genre: realGenre) : m;
        return scorer.percentForMovie(scoring).toDouble();
      },
      quality: (m) => scorer.qualityFor(
        Recommendation(kind: RecommendationKind.movie, movie: m),
        cached:
            tmdb.peekMovieLight(m.title, year: m.year > 0 ? m.year : null) ??
                enrichments[m.id],
      ),
      title: (m) => m.title,
    );
  }

  /// Vrai genre TMDB déjà résolu pour un film, lu **sans réseau** dans le cache
  /// Hive partagé. C'est EXACTEMENT la source du badge de tuile :
  /// `movieRealGenreProvider` passe par `searchMovieLight`, qui écrit la même
  /// clé (`tmdb:grid:<titre>:<année>`) dans la même boîte. Le tri et le badge
  /// affiché ne divergent donc plus. La carte d'enrichissement (`enrichments`,
  /// indexée par id) sert de repli.
  String _realGenreOf(
    TmdbService tmdb,
    Movie m,
    Map<String, TmdbRankEntry> enrichments,
  ) {
    final resolved = _resolvedGenres[MovieGenreQuery(
      id: m.id,
      title: m.title,
      year: m.year,
      catalogGenre: m.genre,
    )];
    if (resolved != null) return resolved;
    final peek = tmdb
            .peekMovieLight(m.title, year: m.year > 0 ? m.year : null)
            ?.genreNames ??
        '';
    if (peek.isNotEmpty) return peek;
    return enrichments[m.id]?.genreNames ?? '';
  }

  /// Clé de tri transmise au pipeline (détermine l'égalité de son cache).
  ///
  /// Pour l'affinité, l'ordre dépend du profil courant (genres favoris, favoris,
  /// contenus vus, titres TMDB) : la clé embarque donc une signature de ce
  /// contexte et la révision des genres résolus.
  String _pipelineSortKey(SortMode mode) {
    if (mode != SortMode.affinity && mode != SortMode.affinityAsc) {
      return mode.name;
    }
    final scorer = ref.read(profileAffinityScorerProvider);
    if (scorer == null) return '${mode.name}|none';
    return '${mode.name}|${scorer.favoriteGenres.join('\u0001')}'
        '|${scorer.favoriteIds.hashCode}'
        '|${scorer.seenIds.hashCode}'
        '|${scorer.tmdbTitles.hashCode}'
        '|${identityHashCode(scorer.rankingGenres)}'
        '|${identityHashCode(scorer.rankingMetadata)}'
        '|${identityHashCode(ref.read(vodGridEnrichmentsProvider).value)}'
        '|$_affinityGenreRevision';
  }

  static SortMode _sortModeFrom(String name) {
    if (name.startsWith('affinity')) {
      return name.startsWith('affinityAsc')
          ? SortMode.affinityAsc
          : SortMode.affinity;
    }
    return SortMode.values.firstWhere((m) => m.name == name);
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
    final categoriesAsync = ref.watch(vodCategoriesProvider);
    final favoriteEntries = ref.watch(favoritesProvider);
    final recentEntries = ref.watch(recentlyWatchedProvider);
    // Contexte d'affinité matchmaking : alimente le badge sur chaque tuile.
    final affinity = ref.watch(profileAffinityScorerProvider);
    // Catégories masquées pour l'abonnement actif (persistées par abonnement).
    final hiddenCategories =
        ref.watch(vodCategoryFilterProvider).hiddenVodCategoryIds;
    final enrichments = ref.watch(vodGridEnrichmentsProvider).value ?? const {};
    final dbSort = _dbSortFor(_selectedSortMode);
    // Favoris, récents, nouveautés et « Pour vous » sont de petits ensembles :
    // même quand le tri exige le chemin mémoire (affinité, reprise…), ils
    // restent sur SQLite, chargés d'un coup puis triés en mémoire. Le chemin
    // mémoire ne connaît ni « Nouveautés » ni « Pour vous » : il affichait
    // « aucun résultat » et retirait ces catégories du rail.
    final memorySortOnSmallSet =
        dbSort == null && isLocalCategory(_selectedCategoryId);
    final parental = ref.watch(contentFilterProvider);
    final dbKeyAsync = ref.watch(catalogDbKeyProvider(CatalogKind.vod));
    final dbKey = dbKeyAsync.value;
    if ((dbSort != null || memorySortOnSmallSet) &&
        dbKey == null &&
        dbKeyAsync.isLoading) {
      return Scaffold(
        appBar: _buildAppBar(context, l),
        body: CatalogPreviewLoading(
          kind: CatalogPreviewKind.vod,
          message: l.catalogLoading,
        ),
      );
    }
    if (dbKey != null && (dbSort != null || memorySortOnSmallSet)) {
      if (_addedDatesKey != dbKey) {
        _addedDatesKey = dbKey;
        CatalogDb.instance.hasAddedDates(CatalogKind.vod, dbKey).then((ok) {
          if (mounted && _addedDatesKey == dbKey && ok != _hasAddedDates) {
            setState(() => _hasAddedDates = ok);
          }
        });
      }
      final forYouProfile = ref.watch(currentProfileProvider);
      if (forYouProfile != null) {
        final cacheKey = '${forYouProfile.id}|movies';
        // Le recalcul de « Pour vous » relit tout le catalogue (plus de 30 s
        // sur la TV) : lancé dès l'affichage de la liste, il retardait les
        // jaquettes d'environ 6 s. On ne le démarre qu'à la sélection de la
        // catégorie ; sinon la dernière sélection enregistrée est affichée.
        final recos = _selectedCategoryId == kCatForYou
            ? ref.watch(matchmakingTabProvider(forYouProfile.id)).value?.movies
            : null;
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
      final vodFavIds = favoriteEntries.values
          .where((e) => e.type == ContentType.vod)
          .map((e) => e.id)
          .toSet();
      final vodRecentIds = recentEntries.values
          .where((e) => e.type == ContentType.vod)
          .map((e) => e.id)
          .toSet();
      final effectiveSort = _selectedCategoryId == kCatNew
          ? (_hasAddedDates ? CatalogSort.recentlyAdded : CatalogSort.year)
          : (dbSort ?? CatalogSort.recentlyAdded);
      _syncDb(
        dbKey,
        effectiveSort,
        _dbFilter(hiddenCategories, vodFavIds, vodRecentIds, parental),
        hiddenCategories,
        vodFavIds,
        vodRecentIds,
        parental,
        ref.watch(catalogDbRevisionProvider),
        loadAll: memorySortOnSmallSet,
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
        ..._withRealCounts(serverCategories, _dbCounts),
      ];
      _railIds = [for (final c in rail) c.id];
      if (!_initialWarmDone && (_pager?.loaded ?? false)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _warmInitial();
        });
      }
      final loadedItems = (_pager?.loaded ?? false) ? _pager!.items : _staleItems;
      return Scaffold(
        appBar: _buildAppBar(context, l),
        body: TvSafeArea(
          minimum: EdgeInsets.zero,
          child: _layout(
            context,
            l,
            rail,
            List<Movie>.unmodifiable(
              // Le tri SQL n'existe pas pour ce mode : l'ensemble est entier
              // en mémoire, on le trie ici.
              dbSort == null
                  ? _sortAndMapBack(loadedItems, _selectedSortMode.name)
                  : loadedItems,
            ),
            enrichments,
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
    final moviesAsync = ref.watch(moviesProvider);
    return Scaffold(
      appBar: _buildAppBar(context, l),
      body: TvSafeArea(
        minimum: EdgeInsets.zero,
        child: moviesAsync.when(
          data: (movies) {
            if (movies.isEmpty) {
              return EmptyState(
                icon: Icons.movie_outlined,
                title: l.noMoviesAvailable,
                message: l.catalogNoMovies,
              );
            }
            final vodFavIds = favoriteEntries.values
                .where((e) => e.type == ContentType.vod)
                .map((e) => e.id)
                .toSet();
            final vodRecentIds = recentEntries.values
                .where((e) => e.type == ContentType.vod)
                .map((e) => e.id)
                .toSet();
            // Un seul passage sur le catalogue : categories, filtres, recherche
            // et tri sont memoises dans le pipeline.
            final catalog = _pipeline.apply(
              movies: movies,
              hiddenCategories: hiddenCategories,
              categoryId: _selectedCategoryId,
              favoriteIds: vodFavIds,
              recentIds: vodRecentIds,
              query: _search.applied,
              sortMode: _pipelineSortKey(_selectedSortMode),
            );
            final visibleMovies = catalog.visibleMovies;
            final serverCategories =
                (categoriesAsync.value ?? <MediaCategory>[])
                    .where((c) => !hiddenCategories.contains(c.id))
                    .toList(growable: false);
            // Les compteurs du rail viennent du pipeline, qui les a déjà
            // calculés sur les films hors catégories masquées. On ne recompte
            // donc pas 100 000 films à chaque build.
            final categories = _withRealCounts(
              serverCategories,
              catalog.categoryCounts,
            );
            final railCategories = <MediaCategory>[
              MediaCategory(
                id: '',
                name: l.catalogAll,
                count: catalog.visibleCount,
              ),
              MediaCategory(
                id: 'fav',
                name: l.favorites,
                count: catalog.favoriteCount,
              ),
              MediaCategory(
                id: 'recent',
                name: l.recentlyWatched,
                count: catalog.recentCount,
              ),
              // Sans ces deux entrées, elles disparaissaient du rail dès que le
              // tri passait par la mémoire ; les choisir revient sur SQLite.
              MediaCategory(id: kCatNew, name: l.catalogNewReleases),
              MediaCategory(
                id: kCatForYou,
                name: l.forYou,
                count: _forYouIds.length,
              ),
              ...categories,
            ];

            return _layout(
              context,
              l,
              railCategories,
              visibleMovies,
              enrichments,
              affinity,
            );
          },
          loading: () => CatalogPreviewLoading(
            kind: CatalogPreviewKind.vod,
            message: l.catalogLoading,
          ),
          error: (err, _) => ErrorState(
            icon: Icons.movie_outlined,
            title: l.moviesUnavailable,
            message: userFriendlyError(err),
            onRetry: () => ref.invalidate(moviesProvider),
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
          l.films,
          trailing: Row(
            children: [
              Expanded(
                child: DpadSearchField(
                  controller: _search.text,
                  focusNode: _searchFocus,
                  hint: l.catalogSearchMovies,
                  onChanged: _search.onChanged,
                  onSubmitted: (_) => _search.submit(),
                  onEditingChanged: _search.setEditing,
                  onEditStart: _onSearchEditStart,
                  onNavigateDown: _onSearchDown,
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
    List<Movie> visibleMovies,
    Map<String, TmdbRankEntry> enrichments,
    ProfileAffinityScorer? affinity, {
    ScrollController? scrollController,
    bool listLoading = false,
  }) {
    final subscription = ref.watch(activeSubscriptionProvider);
    final subscriptionId = subscription?.id;
    if (visibleMovies.isNotEmpty &&
        _selectedCategoryId.isEmpty &&
        _search.applied.isEmpty &&
        !listLoading) {
      saveCatalogPreview(ref, CatalogPreviewKind.vod, [
        for (final m in visibleMovies.take(CatalogPreviewCache.maxItems))
          CatalogPreviewItem(id: m.id, title: m.title, imageUrl: m.posterUrl),
      ]);
    }
    final changes = subscriptionId == null
        ? const CategoryChanges()
        : ref
                .watch(
                  categoryIncreasesProvider(
                    (
                      subscriptionId: subscriptionId,
                      catalog: CategoryCatalog.movies,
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
            for (var i = 0; i < visibleMovies.length; i++)
              visibleMovies[i].id: i,
          }
        : null;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CategoriesRail(
          categories: railCategories,
          fontScale: kCatalogRailFontScale,
          fontBoost: kCatalogRailFontBoost,
          spacingScale: kCatalogRailSpacingScale,
          increasedCounts: {
            ...changes.categories,
            if (changes.newIds.isNotEmpty)
              kCatNew: (total: 0, added: math.min(changes.newIds.length, 75)),
          },
          selectedId: _selectedCategoryId,
          focusSelectedOnMount: ref.read(tvModeNotifierProvider).enabled,
          onSelected: (id) {
            _clearSearchAfterUse();
            setState(() => _selectedCategoryId = id);
          },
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
              CatalogSearchSuggestions(
                search: _search,
                onChosen: _searchFocus.requestFocus,
              ),
              Expanded(
                child: visibleMovies.isEmpty && listLoading
                    ? (_selectedCategoryId.isEmpty
                        ? CatalogPreviewLoading(
                            kind: CatalogPreviewKind.vod,
                            message: l.catalogLoading,
                          )
                        : const Center(child: OrbitDelayedLoadingIndicator()))
                    : visibleMovies.isEmpty
                        ? EmptyState(
                            icon: Icons.movie_outlined,
                            title: _selectedCategoryId == 'fav'
                                ? l.noFavoriteMovies
                                : _selectedCategoryId == 'recent'
                                    ? l.catalogNoRecentMovies
                                    : _selectedCategoryId.isEmpty
                                        ? l.catalogNoResults
                                        : l.catalogNoMoviesInCategory,
                            message: _selectedCategoryId == 'fav'
                                ? l.catalogMovieFavoriteHint
                                : _selectedCategoryId == 'recent'
                                    ? l.catalogRecentMoviesHint
                                    : _selectedCategoryId.isEmpty
                                        ? l.catalogMovieSearchEmpty
                                        : l.catalogMovieCategoryEmpty,
                          )
                        : PosterWarmupGate(
                            warmKey:
                                'vod|${subscription?.id}|$_selectedCategoryId',
                            urls: [for (final m in visibleMovies) m.posterUrl],
                            headersFor: _posterHeaders,
                            decodeWidth: mediaCardPosterDecodeWidth(context),
                            child: DirectionalFocusBoundary(
                            lockedAxis: Axis.vertical,
                            child: GridView.builder(
                              cacheExtent: 900,
                              controller: scrollController,
                              padding:
                                  const EdgeInsets.fromLTRB(16, 16, 16, 16),
                              gridDelegate: mediaCardGridDelegate(
                                context,
                                childAspectRatio: 0.55,
                              ),
                              itemCount: visibleMovies.length,
                              findChildIndexCallback: indexById == null
                                  ? null
                                  : (key) => key is ValueKey<String>
                                      ? indexById[key.value]
                                      : null,
                              itemBuilder: (context, index) {
                                final movie = visibleMovies[index];
                                return _VodTile(
                                  key:
                                      isAffinitySort || scrollController != null
                                          ? ValueKey(movie.id)
                                          : null,
                                  movie: movie,
                                  isRecentCategory:
                                      _selectedCategoryId == 'recent',
                                  highlightTitle: changes.newIds.contains(
                                    movieChangeId(
                                      movie,
                                      isM3u: subscription?.type ==
                                          SubscriptionType.m3u,
                                    ),
                                  ),
                                  enrichment: enrichments[movie.id],
                                  affinity: affinity,
                                  cachedGenre: tmdb == null
                                      ? ''
                                      : _realGenreOf(tmdb, movie, enrichments),
                                  onGenreResolved: _onGenreResolved,
                                  slowTmdbFallback: index < 15,
                                  onReturned: _clearSearchAfterUse,
                                  onFocusChange: (focused) => _detailWarmer
                                      .focusChanged(movie, focused),
                                );
                              },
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
    Map<String, int> countsByCategory,
  ) {
    return serverCategories
        .where((c) => c.id.isNotEmpty && (countsByCategory[c.id] ?? 0) > 0)
        .map((c) => c.copyWith(count: countsByCategory[c.id] ?? 0))
        .toList();
  }
}
