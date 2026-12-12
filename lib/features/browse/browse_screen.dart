import 'package:material_ui/material_ui.dart';
import 'package:orbit_3d_flutter/core/widgets/directional_focus_boundary.dart';
import 'package:orbit_3d_flutter/core/utils/device_type.dart';
import 'package:orbit_3d_flutter/core/utils/logger_service.dart';
import 'package:orbit_3d_flutter/core/widgets/orbit_cached_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:orbit_3d_flutter/core/widgets/dpad_search_field.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_focus.dart';
import 'package:orbit_3d_flutter/core/widgets/widgets.dart';
import 'package:orbit_3d_flutter/core/services/media_library_manager.dart';
import 'package:orbit_3d_flutter/core/services/affinity_sorter.dart';
import 'package:orbit_3d_flutter/features/settings/widgets/sort_options_dialog.dart';
import 'package:orbit_3d_flutter/features/settings/widgets/sort_toolbar_buttons.dart';
import 'package:orbit_3d_flutter/models/category.dart';
import 'package:orbit_3d_flutter/models/favorite_entry.dart';
import 'package:orbit_3d_flutter/models/movie.dart';
import 'package:orbit_3d_flutter/models/movie_compact.dart';
import 'package:orbit_3d_flutter/models/series.dart';
import 'package:orbit_3d_flutter/models/series_compact.dart';
import 'package:orbit_3d_flutter/models/tmdb_rank_entry.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/providers/vod_category_filter_provider.dart';
import 'package:orbit_3d_flutter/providers/matchmaking_provider.dart';
import 'package:orbit_3d_flutter/models/recommendation.dart';
import 'package:orbit_3d_flutter/providers/favorites_provider.dart';
import 'package:orbit_3d_flutter/providers/recently_watched_provider.dart';
import 'package:orbit_3d_flutter/features/favorites/widgets/favorite_toggle.dart';
import 'package:orbit_3d_flutter/features/favorites/widgets/recent_actions_dialog.dart';
import 'package:orbit_3d_flutter/services/user_friendly_error.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';

part 'browse_rankings.dart';
part 'browse_tabs.dart';

/// Nombre maximal d'éléments affichés par grille (Films / Séries).
const int kBrowseGridCap = 50;

enum _BrowseTab { films, series, rankings }

class BrowseScreen extends ConsumerStatefulWidget {
  const BrowseScreen({super.key});

  @override
  ConsumerState<BrowseScreen> createState() => _BrowseScreenState();
}

class _BrowseScreenState extends ConsumerState<BrowseScreen> {
  _BrowseTab _tab = _BrowseTab.films;
  String _selectedCategoryId = '';
  SortMode _selectedSortMode = SortMode.recentlyAdded;
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _openSortDialog() {
    SortOptionsDialogTV.show(
      context,
      currentMode: _selectedSortMode,
      withAffinity: true,
      onSortSelected: (newMode) => setState(() => _selectedSortMode = newMode),
    );
  }

  void _selectTab(_BrowseTab tab) {
    if (tab == _tab) return;
    setState(() {
      _tab = tab;
      _selectedCategoryId = '';
      _query = '';
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    ref.watch(favoritesProvider);
    ref.watch(recentlyWatchedProvider);
    return Scaffold(
      appBar: AppBar(
        leading: context.canPop()
            ? IconButton(
                icon: const Icon(Icons.arrow_back_rounded),
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                onPressed: () => context.pop(),
              )
            : null,
        centerTitle: false,
        title: OrbitAppBarTitle(
          l.menuContent,
          trailing: _tab == _BrowseTab.rankings
              ? null
              : DpadSearchField(
                  controller: _searchController,
                  hint: _tab == _BrowseTab.series
                      ? l.catalogSearchSeries
                      : l.catalogSearchMovies,
                  onChanged: (value) => setState(() => _query = value),
                ),
        ),
        actions: [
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
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _BrowseTabBar(
            selected: _tab,
            onSelected: _selectTab,
            colors: scheme,
          ),
          Expanded(
            child: switch (_tab) {
              _BrowseTab.films => _buildMovieView(),
              _BrowseTab.series => _buildSeriesView(),
              _BrowseTab.rankings => const RankingsView(),
            },
          ),
        ],
      ),
    );
  }

  // ==================== FILMS ====================

  Widget _buildMovieView() {
    final l = AppLocalizations.of(context);
    final moviesAsync = ref.watch(moviesCompactProvider);
    final categoriesAsync = ref.watch(vodCategoriesProvider);
    return moviesAsync.when(
      data: (movies) {
        if (movies.isEmpty) {
          return EmptyState(
            icon: Icons.movie_outlined,
            title: l.noMoviesAvailable,
            message: l.catalogNoMovies,
          );
        }
        final filtered = _filterMoviesCompact(movies);
        return _buildContent(
          icon: Icons.movie_outlined,
          title: l.films,
          categories:
              categoriesAsync.value ?? _categoriesFromMoviesCompact(movies),
          items: filtered,
          isSeries: false,
          allItems: movies,
        );
      },
      loading: () => LoadingState(message: l.browseLoading),
      error: (err, _) => ErrorState(
        icon: Icons.movie_outlined,
        title: l.moviesUnavailable,
        message: userFriendlyError(err),
        onRetry: () => ref.invalidate(moviesCompactProvider),
      ),
    );
  }

  List<MovieCompact> _filterMoviesCompact(List<MovieCompact> movies) {
    final hidden = ref.watch(vodCategoryFilterProvider).hiddenVodCategoryIds;
    final favIds = ref
        .read(favoritesProvider)
        .values
        .where((e) => e.type == ContentType.vod)
        .map((e) => e.id)
        .toSet();
    final recentIds = ref
        .read(recentlyWatchedProvider)
        .values
        .where((e) => e.type == ContentType.vod)
        .map((e) => e.id)
        .toSet();
    final q = _query.trim().toLowerCase();
    return movies.where((m) {
      if (hidden.contains(m.categoryId)) return false;
      switch (_selectedCategoryId) {
        case 'fav':
          if (!favIds.contains(m.id)) return false;
        case 'recent':
          if (!recentIds.contains(m.id)) return false;
        case '':
          break;
        default:
          if (m.categoryId != _selectedCategoryId) return false;
      }
      if (q.isEmpty) return true;
      return m.title.toLowerCase().contains(q) ||
          m.genre.toLowerCase().contains(q);
    }).toList();
  }

  // ==================== SÉRIES ====================

  Widget _buildSeriesView() {
    final l = AppLocalizations.of(context);
    final seriesAsync = ref.watch(seriesCompactProvider);
    final categoriesAsync = ref.watch(seriesCategoriesProvider);
    return seriesAsync.when(
      data: (seriesList) {
        if (seriesList.isEmpty) {
          return EmptyState(
            icon: Icons.tv,
            title: l.noSeriesAvailable,
            message: l.catalogNoSeries,
          );
        }
        final filtered = _filterSeriesCompact(seriesList);
        return _buildContent(
          icon: Icons.tv,
          title: l.series,
          categories:
              categoriesAsync.value ?? _categoriesFromSeriesCompact(seriesList),
          items: filtered,
          isSeries: true,
          allItems: seriesList,
        );
      },
      loading: () => LoadingState(message: l.browseLoading),
      error: (err, _) => ErrorState(
        icon: Icons.tv,
        title: l.seriesUnavailable,
        message: userFriendlyError(err),
        onRetry: () => ref.invalidate(seriesCompactProvider),
      ),
    );
  }

  List<SeriesCompact> _filterSeriesCompact(List<SeriesCompact> seriesList) {
    final hidden = ref.watch(vodCategoryFilterProvider).hiddenSeriesCategoryIds;
    final favIds = ref
        .read(favoritesProvider)
        .values
        .where((e) => e.type == ContentType.series)
        .map((e) => e.id)
        .toSet();
    final recentIds = ref
        .read(recentlyWatchedProvider)
        .values
        .where((e) => e.type == ContentType.series)
        .map((e) => e.id)
        .toSet();
    final q = _query.trim().toLowerCase();
    return seriesList.where((s) {
      if (hidden.contains(s.categoryId)) return false;
      switch (_selectedCategoryId) {
        case 'fav':
          if (!favIds.contains(s.id)) return false;
        case 'recent':
          if (!recentIds.contains(s.id)) return false;
        case '':
          break;
        default:
          if (s.categoryId != _selectedCategoryId) return false;
      }
      if (q.isEmpty) return true;
      return s.title.toLowerCase().contains(q) ||
          s.genre.toLowerCase().contains(q);
    }).toList();
  }

  // ==================== CONTENU COMMUN (rail + grille) ====================

  /// [items] est déjà filtré (catégorie + recherche). On trie, on plafonne à
  /// [kBrowseGridCap] et on rend la grille de tuiles focusables.
  Widget _buildContent({
    required IconData icon,
    required String title,
    required List<MediaCategory> categories,
    required List<Object> items,
    required bool isSeries,
    required List<Object> allItems,
  }) {
    final l = AppLocalizations.of(context);
    final scorer = ref.watch(profileAffinityScorerProvider);
    final List<Object> visible;
    if (_selectedSortMode == SortMode.affinity ||
        _selectedSortMode == SortMode.affinityAsc) {
      // Tri par affinité : on réutilise le score de la tuile (même tuile, même
      // logique corrective que Films/Séries), donc l'ordre et le badge sont
      // forcément cohérents. Sans profil, aucun badge n'est affiché.
      if (scorer == null) {
        visible = items.take(kBrowseGridCap).toList();
      } else {
        final descending = _selectedSortMode != SortMode.affinityAsc;
        final tmdb = ref.read(tmdbAffinityServiceProvider);
        final ordered = sortByAffinityDesc<Object>(
          items,
          descending: descending,
          score: (e) =>
              (_affinityPercentForWith(scorer, e, isSeries) ?? 0).toDouble(),
          quality: (e) {
            final reco = _recommendationFor(e, isSeries);
            if (reco == null) return 6;
            final cached = isSeries
                ? tmdb.peekTvLight(reco.title,
                    year: reco.year > 0 ? reco.year : null,)
                : tmdb.peekMovieLight(reco.title,
                    year: reco.year > 0 ? reco.year : null,);
            return scorer.qualityFor(reco, cached: cached);
          },
          title: _titleOf,
        );
        visible = ordered.take(kBrowseGridCap).toList();
      }
    } else {
      final libraryManager = ref.read(mediaLibraryManagerProvider);
      final mediaItems =
          items.map((e) => _toMediaItem(e, isSeries: isSeries)).toList();
      final sortedItems =
          libraryManager.applySort(mediaItems, _selectedSortMode);
      final capped = sortedItems.take(kBrowseGridCap).toList();

      final byId = <String, Object>{
        for (final e in items)
          if (_idOf(e).isNotEmpty) _idOf(e): e,
      };
      visible =
          capped.map<Object>((item) => byId[item.id] ?? items.first).toList();
    }

    final contentType = isSeries ? ContentType.series : ContentType.vod;
    // Les catégories masquées (par abonnement) disparaissent du rail, et les
    // compteurs « Tous / Favoris / Récemment » ignorent leurs contenus.
    final filterState = ref.watch(vodCategoryFilterProvider);
    final hidden = isSeries
        ? filterState.hiddenSeriesCategoryIds
        : filterState.hiddenVodCategoryIds;
    final visibleAllItems = hidden.isEmpty
        ? allItems
        : allItems
            .where((e) => !hidden.contains(_categoryIdOf(e)))
            .toList(growable: false);
    final visibleCategories =
        categories.where((c) => !hidden.contains(c.id)).toList(growable: false);
    final favIds = ref
        .read(favoritesProvider)
        .values
        .where((e) => e.type == contentType)
        .map((e) => e.id)
        .toSet();
    final recentIds = ref
        .read(recentlyWatchedProvider)
        .values
        .where((e) => e.type == contentType)
        .map((e) => e.id)
        .toSet();
    final railCategories = <MediaCategory>[
      MediaCategory(id: '', name: l.catalogAll, count: visibleAllItems.length),
      MediaCategory(
        id: 'fav',
        name: l.favorites,
        count: visibleAllItems.where((e) => favIds.contains(_idOf(e))).length,
      ),
      MediaCategory(
        id: 'recent',
        name: l.recentlyWatched,
        count: visibleAllItems.where((e) => recentIds.contains(_idOf(e))).length,
      ),
      ...visibleCategories,
    ];

    final indexById = <String, int>{
      for (var i = 0; i < visible.length; i++) _idOf(visible[i]): i,
    };
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CategoriesRail(
          categories: railCategories,
          selectedId: _selectedCategoryId,
          onSelected: (id) => setState(() => _selectedCategoryId = id),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: visible.isEmpty
                    ? EmptyState(
                        icon: icon,
                        title: _selectedCategoryId == 'fav'
                            ? isSeries
                                ? l.noFavoriteSeries
                                : l.noFavoriteMovies
                            : _selectedCategoryId == 'recent'
                                ? isSeries
                                    ? l.catalogNoRecentSeries
                                    : l.catalogNoRecentMovies
                                : l.catalogNoResults,
                        message: _selectedCategoryId == 'fav'
                            ? l.browseFavoriteHint
                            : _selectedCategoryId == 'recent'
                                ? l.browseRecentHint
                                : l.browseSearchEmpty,
                      )
                    : DirectionalFocusBoundary(
                        lockedAxis: Axis.vertical,
                        child: CustomScrollView(
                          slivers: [
                            SliverToBoxAdapter(
                              child: SectionHeader(
                                icon: icon,
                                title: title,
                                subtitle: l.browseTitlesCount(
                                  visible.length,
                                  items.length,
                                ),
                              ),
                            ),
                            SliverPadding(
                              padding: EdgeInsets.fromLTRB(
                                context.screenPadding,
                                8,
                                context.screenPadding,
                                16,
                              ),
                              sliver: SliverGrid(
                                gridDelegate: mediaCardGridDelegate(
                                  context,
                                  childAspectRatio: 0.55,
                                ),
                                delegate: SliverChildBuilderDelegate(
                                  (context, index) => _buildCard(
                                    visible[index],
                                    isSeries,
                                    scorer,
                                    key: ValueKey(_idOf(visible[index])),
                                  ),
                                  childCount: visible.length,
                                  findChildIndexCallback: (key) =>
                                      key is ValueKey<String>
                                          ? indexById[key.value]
                                          : null,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
              ),
              if (_selectedCategoryId == 'recent')
                _UniversalCategoryRail(
                  categories: _universalCategories(),
                  onSelected: _selectUniversalCategory,
                ),
            ],
          ),
        ),
      ],
    );
  }

  MediaItem _toMediaItem(Object e, {required bool isSeries}) {
    // Les écrans de navigation travaillent désormais sur les modèles compacts
    // ([MovieCompact] / [SeriesCompact]) : l'URL de stream est reconstruite
    // à la volée par le modèle complet, absent ici par économie de RAM.
    if (e is SeriesCompact) {
      return MediaItem(
        id: e.id,
        title: e.title,
        streamUrl: '',
        posterUrl: e.coverUrl,
        categoryId: e.categoryId,
        rating: e.rating,
        releaseYear: e.year,
        durationMinutes: 0,
        addedDate: e.addedDate,
      );
    }
    if (e is MovieCompact) {
      return MediaItem(
        id: e.id,
        title: e.title,
        streamUrl: '',
        posterUrl: e.posterUrl,
        categoryId: e.categoryId,
        rating: e.rating,
        releaseYear: e.year,
        durationMinutes: 0,
        addedDate: e.addedDate,
      );
    }
    if (isSeries) {
      final s = e as Series;
      return MediaItem(
        id: s.id,
        title: s.title,
        streamUrl: '',
        posterUrl: s.coverUrl,
        categoryId: s.categoryId,
        rating: s.rating,
        releaseYear: s.year,
        durationMinutes: 0,
        addedDate: s.addedDate,
      );
    }
    final m = e as Movie;
    return MediaItem(
      id: m.id,
      title: m.title,
      streamUrl: m.streamUrl,
      posterUrl: m.posterUrl,
      categoryId: m.categoryId,
      rating: m.rating,
      releaseYear: m.year,
      durationMinutes: 0,
      addedDate: m.addedDate,
    );
  }

  String _idOf(Object item) {
    if (item is MovieCompact) return item.id;
    if (item is SeriesCompact) return item.id;
    if (item is Series) return item.id;
    if (item is Movie) return item.id;
    return '';
  }

  String _categoryIdOf(Object item) {
    if (item is MovieCompact) return item.categoryId;
    if (item is SeriesCompact) return item.categoryId;
    if (item is Series) return item.categoryId;
    if (item is Movie) return item.categoryId;
    return '';
  }

  String _titleOf(Object item) {
    if (item is MovieCompact) return item.title;
    if (item is SeriesCompact) return item.title;
    if (item is Series) return item.title;
    if (item is Movie) return item.title;
    return '';
  }

  String _posterOf(Object item) {
    if (item is MovieCompact) return item.posterUrl;
    if (item is SeriesCompact) return item.coverUrl;
    if (item is Series) return item.coverUrl;
    if (item is Movie) return item.posterUrl;
    return '';
  }

  int _yearOf(Object item) {
    if (item is MovieCompact) return item.year;
    if (item is SeriesCompact) return item.year;
    if (item is Series) return item.year;
    if (item is Movie) return item.year;
    return 0;
  }

  String _genreOf(Object item) {
    if (item is MovieCompact) return item.genre;
    if (item is SeriesCompact) return item.genre;
    if (item is Series) return item.genre;
    if (item is Movie) return item.genre;
    return '';
  }

  double _ratingOf(Object item) {
    if (item is MovieCompact) return item.rating;
    if (item is SeriesCompact) return item.rating;
    if (item is Series) return item.rating;
    if (item is Movie) return item.rating;
    return 0.0;
  }

  String _pegiLabelOf(Object item) {
    if (item is SeriesCompact) return item.pegiLabel ?? '';
    if (item is MovieCompact) return item.pegiLabel ?? '';
    if (item is Series) return item.pegiLabel ?? '';
    if (item is Movie) return item.pegiLabel ?? '';
    return '';
  }

  bool _isNewOf(Object item) {
    if (item is SeriesCompact) return item.isNew;
    if (item is MovieCompact) return item.isNew;
    if (item is Series) return item.isNew;
    if (item is Movie) return item.isNew;
    return false;
  }

  /// Même score pour le tri et les badges.
  int? _affinityPercentForWith(
    ProfileAffinityScorer scorer,
    Object item,
    bool isSeries,
  ) {
    final reco = _recommendationFor(item, isSeries);
    return reco == null ? null : scorer.percentFor(reco);
  }

  Recommendation? _recommendationFor(Object item, bool isSeries) {
    if (item is Movie) {
      return Recommendation(kind: RecommendationKind.movie, movie: item);
    }
    if (item is Series) {
      return Recommendation(kind: RecommendationKind.series, series: item);
    }
    // Modèles compacts : on reconstruit un Recommendation à partir des seules
    // métadonnées présentes sur la tuile (titre / genre / note), ce qui donne
    // exactement le même calcul que le module matchmaking.
    final title = _titleOf(item);
    if (title.isEmpty) return null;
    final rawRating = _ratingOf(item);
    return Recommendation.fromMetadata(
      kind: isSeries ? RecommendationKind.series : RecommendationKind.movie,
      id: _idOf(item),
      title: title,
      year: _yearOf(item),
      genre: _genreOf(item),
      rating: rawRating.toDouble(),
    );
  }

  Widget _buildCard(
    Object item,
    bool isSeries,
    ProfileAffinityScorer? scorer, {
    Key? key,
  }) {
    final l = AppLocalizations.of(context);
    final type = isSeries ? ContentType.series : ContentType.vod;
    // Affinité matchmaking du profil courant, calculée sur le modèle complet
    // quand on l'a, sinon reconstruite à partir des métadonnées de la tuile.
    final affinityPercent =
        scorer == null ? null : _affinityPercentForWith(scorer, item, isSeries);

    void onOpen() {
      if (isSeries) {
        context.push(
          '/series/detail?id=${Uri.encodeComponent(_idOf(item))}'
          '&title=${Uri.encodeComponent(_titleOf(item))}',
        );
      } else {
        // Modèle compact : on passe l'identifiant, l'écran de détail recharge
        // la fiche complète (et l'URL de stream) depuis le panel.
        context.push('/vod/detail?id=${Uri.encodeComponent(_idOf(item))}');
      }
    }

    void onLongPress() {
      final notifier = ref.read(favoritesProvider.notifier);
      final title = _titleOf(item);
      final poster = _posterOf(item);
      final year = _yearOf(item);
      final genre = _genreOf(item);
      if (_selectedCategoryId == 'recent') {
        showRecentActions(
          context,
          ref,
          FavoriteEntry(
            type: type,
            id: _idOf(item),
            title: title,
            posterUrl: poster,
            subtitle: year > 0 ? '$year' : genre,
          ),
        );
        return;
      }
      final wasFavorite = notifier.isFavorite(type, _idOf(item));
      notifier.toggle(
        FavoriteEntry(
          type: type,
          id: _idOf(item),
          title: title,
          posterUrl: poster,
          subtitle: year > 0 ? '$year' : genre,
        ),
      );
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              wasFavorite
                  ? l.removedFromFavorites(title)
                  : l.addedToFavorites(title),
            ),
            duration: const Duration(milliseconds: 1500),
          ),
        );
    }

    final cardTitle = _titleOf(item);
    final poster = _posterOf(item);
    final year = _yearOf(item);
    final genre = _genreOf(item);
    final rating = _ratingOf(item);
    final ageLabel = _pegiLabelOf(item);
    final isNew = _isNewOf(item);

    return TvFocus(
      key: key,
      onActivate: onOpen,
      onLongPress: _selectedCategoryId == 'recent' ? onLongPress : null,
      child: MediaCard(
        titleOverlay: true,
        focusable: false,
        title: cardTitle,
        posterUrl: poster,
        year: year,
        // Catégorie retirée de la tuile (alignement chaînes).
        genre: '',
        rating: rating,
        ageLabel: ageLabel,
        fallbackIcon: isSeries ? Icons.tv : Icons.movie_outlined,
        // `contain` : l'affiche ne déborde plus de la tuile.
        posterFit: BoxFit.contain,
        posterPadding: const EdgeInsets.all(6),
        matchPercent: affinityPercent,
        favoriteOverlay: FavoriteToggle.overlay(
          entry: FavoriteEntry(
            type: type,
            id: _idOf(item),
            title: cardTitle,
            posterUrl: poster,
            subtitle: year > 0 ? '$year' : genre,
          ),
        ),
        onTap: onOpen,
        onLongPress: onLongPress,
        isNew: isNew,
      ),
    );
  }

  // ==================== HELPERS ====================

  /// Catégories « universelles » : fusion des catégories films + séries
  /// (dédupliquées par id), servies sous la grille « Récemment ».
  List<MediaCategory> _universalCategories() {
    final vod = ref.watch(vodCategoriesProvider);
    final series = ref.watch(seriesCategoriesProvider);
    final vodList = vod.value ??
        _categoriesFromMoviesCompact(
          ref.watch(moviesCompactProvider).value ?? const <MovieCompact>[],
        );
    final seriesCats = series.value ??
        _categoriesFromSeriesCompact(
          ref.watch(seriesCompactProvider).value ?? const <SeriesCompact>[],
        );
    final merged = <String, MediaCategory>{};
    void add(MediaCategory c) {
      if (c.id.isEmpty) return;
      final existing = merged[c.id];
      merged[c.id] = existing == null
          ? c
          : MediaCategory(
              id: c.id,
              name: existing.name,
              count: existing.count + c.count,
            );
    }

    for (final c in [...vodList, ...seriesCats]) {
      add(c);
    }
    return merged.values.toList();
  }

  /// Sélectionne une catégorie depuis le rail universel : dans l'onglet courant
  /// si elle y existe, sinon on bascule sur l'autre onglet.
  void _selectUniversalCategory(MediaCategory cat) {
    final currentCats = _tab == _BrowseTab.series
        ? (ref.read(seriesCategoriesProvider).value ?? const <MediaCategory>[])
        : (ref.read(vodCategoriesProvider).value ?? const <MediaCategory>[]);
    if (currentCats.any((c) => c.id == cat.id)) {
      setState(() => _selectedCategoryId = cat.id);
    } else {
      setState(() {
        _tab = _tab == _BrowseTab.series ? _BrowseTab.films : _BrowseTab.series;
        _selectedCategoryId = cat.id;
        _query = '';
      });
    }
  }

  static List<MediaCategory> _categoriesFromMoviesCompact(
    List<MovieCompact> movies,
  ) {
    return _categoriesFrom(movies.map((m) => (m.categoryId, m.genre)));
  }

  static List<MediaCategory> _categoriesFromSeriesCompact(
    List<SeriesCompact> seriesList,
  ) {
    return _categoriesFrom(seriesList.map((s) => (s.categoryId, s.genre)));
  }

  static List<MediaCategory> _categoriesFrom(
    Iterable<(String, String)> items,
  ) {
    final map = <String, List<String>>{};
    final counts = <String, int>{};
    for (final (id, name) in items) {
      if (id.isEmpty) continue;
      map.putIfAbsent(id, () => []).add(name);
      counts[id] = (counts[id] ?? 0) + 1;
    }
    return map.entries.map((e) {
      return MediaCategory(
        id: e.key,
        name: e.value.where((n) => n.isNotEmpty).join(', '),
        count: counts[e.key] ?? 0,
      );
    }).toList();
  }
}
