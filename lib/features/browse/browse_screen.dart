import 'package:flutter/material.dart';
import 'package:orbit_3d_flutter/core/widgets/directional_focus_boundary.dart';
import 'package:orbit_3d_flutter/core/utils/device_type.dart';
import 'package:orbit_3d_flutter/core/utils/logger_service.dart';
import 'package:flutter/rendering.dart';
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
    required List<dynamic> items,
    required bool isSeries,
    required List<dynamic> allItems,
  }) {
    final l = AppLocalizations.of(context);
    final scorer = ref.watch(profileAffinityScorerProvider);
    final List<dynamic> visible;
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
        final ordered = sortByAffinityDesc<dynamic>(
          items,
          descending: descending,
          score: (e) =>
              (_affinityPercentForWith(scorer, e, isSeries) ?? 0).toDouble(),
          quality: (e) {
            final reco = _recommendationFor(e, isSeries);
            if (reco == null) return 6;
            final cached = isSeries
                ? tmdb.peekTvLight(reco.title,
                    year: reco.year > 0 ? reco.year : null)
                : tmdb.peekMovieLight(reco.title,
                    year: reco.year > 0 ? reco.year : null);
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

      final byId = <String, dynamic>{
        for (final e in items)
          if (e.id.isNotEmpty) e.id: e,
      };
      visible =
          capped.map<dynamic>((item) => byId[item.id] ?? items.first).toList();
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
            .where((e) => !hidden.contains(e.categoryId as String))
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
        count: visibleAllItems.where((e) => favIds.contains(e.id)).length,
      ),
      MediaCategory(
        id: 'recent',
        name: l.recentlyWatched,
        count: visibleAllItems.where((e) => recentIds.contains(e.id)).length,
      ),
      ...visibleCategories,
    ];

    final indexById = <String, int>{
      for (var i = 0; i < visible.length; i++) visible[i].id as String: i,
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
                                    key: ValueKey(visible[index].id as String),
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

  MediaItem _toMediaItem(dynamic e, {required bool isSeries}) {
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

  String _titleOf(dynamic item) {
    if (item is MovieCompact) return item.title;
    if (item is SeriesCompact) return item.title;
    if (item is Series) return item.title;
    if (item is Movie) return item.title;
    return '';
  }

  String _posterOf(dynamic item) {
    if (item is MovieCompact) return item.posterUrl;
    if (item is SeriesCompact) return item.coverUrl;
    if (item is Series) return item.coverUrl;
    if (item is Movie) return item.posterUrl;
    return '';
  }

  int _yearOf(dynamic item) {
    if (item is MovieCompact) return item.year;
    if (item is SeriesCompact) return item.year;
    if (item is Series) return item.year;
    if (item is Movie) return item.year;
    return 0;
  }

  String _genreOf(dynamic item) {
    if (item is MovieCompact) return item.genre;
    if (item is SeriesCompact) return item.genre;
    if (item is Series) return item.genre;
    if (item is Movie) return item.genre;
    return '';
  }

  double _ratingOf(dynamic item) {
    if (item is MovieCompact) return item.rating;
    if (item is SeriesCompact) return item.rating;
    if (item is Series) return item.rating;
    if (item is Movie) return item.rating;
    return 0.0;
  }

  String _pegiLabelOf(dynamic item) {
    if (item is SeriesCompact) return item.pegiLabel ?? '';
    if (item is MovieCompact) return item.pegiLabel ?? '';
    if (item is Series) return item.pegiLabel ?? '';
    if (item is Movie) return item.pegiLabel ?? '';
    return '';
  }

  bool _isNewOf(dynamic item) {
    if (item is SeriesCompact) return item.isNew;
    if (item is MovieCompact) return item.isNew;
    if (item is Series) return item.isNew;
    if (item is Movie) return item.isNew;
    return false;
  }

  /// Même score pour le tri et les badges.
  int? _affinityPercentForWith(
    ProfileAffinityScorer scorer,
    dynamic item,
    bool isSeries,
  ) {
    final reco = _recommendationFor(item, isSeries);
    return reco == null ? null : scorer.percentFor(reco);
  }

  Recommendation? _recommendationFor(dynamic item, bool isSeries) {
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
    // Les modèles complet et compact exposent tous deux `rating`.
    final rawRating = item is Movie
        ? item.rating
        : item is Series
            ? item.rating
            : (item as dynamic).rating as double;
    return Recommendation.fromMetadata(
      kind: isSeries ? RecommendationKind.series : RecommendationKind.movie,
      id: item.id as String,
      title: title,
      year: _yearOf(item),
      genre: _genreOf(item),
      rating: rawRating.toDouble(),
    );
  }

  Widget _buildCard(
    dynamic item,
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
          '/series/detail?id=${Uri.encodeComponent(item.id)}'
          '&title=${Uri.encodeComponent(_titleOf(item))}',
        );
      } else {
        // Modèle compact : on passe l'identifiant, l'écran de détail recharge
        // la fiche complète (et l'URL de stream) depuis le panel.
        context.push('/vod/detail?id=${Uri.encodeComponent(item.id)}');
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
            id: item.id,
            title: title,
            posterUrl: poster,
            subtitle: year > 0 ? '$year' : genre,
          ),
        );
        return;
      }
      final wasFavorite = notifier.isFavorite(type, item.id);
      notifier.toggle(
        FavoriteEntry(
          type: type,
          id: item.id,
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
            id: item.id,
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

/// Barre d'onglets Films / Séries / Classements, navigable au D-pad (◀▶).
class _BrowseTabBar extends StatelessWidget {
  const _BrowseTabBar({
    required this.selected,
    required this.onSelected,
    required this.colors,
  });

  final _BrowseTab selected;
  final ValueChanged<_BrowseTab> onSelected;
  final ColorScheme colors;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final tabs = [
      (id: _BrowseTab.films, label: l.films, icon: Icons.movie_outlined),
      (id: _BrowseTab.series, label: l.series, icon: Icons.tv),
      (
        id: _BrowseTab.rankings,
        label: l.browseRankings,
        icon: Icons.leaderboard
      ),
    ];
    return Container(
      color: colors.surfaceContainerLow,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: FocusTraversalGroup(
        policy: ReadingOrderTraversalPolicy(),
        child: Row(
          children: [
            for (final tab in tabs) ...[
              Expanded(
                child: TvFocus(
                  autofocus: tab.id == selected,
                  onActivate: () => onSelected(tab.id),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onSelected(tab.id),
                    child: _BrowseTabPill(
                      label: tab.label,
                      icon: tab.icon,
                      selected: tab.id == selected,
                      color: colors.primary,
                    ),
                  ),
                ),
              ),
              if (tab.id != tabs.last.id) const SizedBox(width: 8),
            ],
          ],
        ),
      ),
    );
  }
}

class _BrowseTabPill extends StatelessWidget {
  const _BrowseTabPill({
    required this.label,
    required this.icon,
    required this.selected,
    required this.color,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      decoration: BoxDecoration(
        color: selected ? color.withValues(alpha: 0.2) : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color:
              selected ? color : scheme.outlineVariant.withValues(alpha: 0.5),
          width: selected ? 2 : 1,
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            icon,
            size: 20,
            color: selected ? color : scheme.onSurfaceVariant,
          ),
          const SizedBox(width: 8),
          Text(
            label,
            style: TextStyle(
              color: selected ? color : scheme.onSurfaceVariant,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              fontSize: 15,
            ),
          ),
        ],
      ),
    );
  }
}

/// Classements populaires TMDB : films + séries.
class RankingsView extends ConsumerStatefulWidget {
  const RankingsView({super.key});

  @override
  ConsumerState<RankingsView> createState() => RankingsViewState();
}

class RankingsViewState extends ConsumerState<RankingsView> {
  _RankSource _movieMode = _RankSource.popular;
  _RankSource _tvMode = _RankSource.popular;

  static const List<_RankSource> _movieSources = [
    _RankSource.popular,
    _RankSource.nowPlaying,
    _RankSource.topRated,
    _RankSource.upcoming,
    _RankSource.trending,
  ];

  static const List<_RankSource> _tvSources = [
    _RankSource.popular,
    _RankSource.onTheAir,
    _RankSource.airingToday,
    _RankSource.topRated,
    _RankSource.trending,
  ];

  FutureProvider<List<TmdbRankEntry>> _providerFor(
    bool isTv,
    _RankSource source,
  ) {
    if (isTv) {
      switch (source) {
        case _RankSource.popular:
          return flixPatrolTvProvider;
        case _RankSource.onTheAir:
          return flixPatrolOnTheAirTvProvider;
        case _RankSource.airingToday:
          return flixPatrolAiringTodayTvProvider;
        case _RankSource.topRated:
          return flixPatrolTopRatedTvProvider;
        case _RankSource.trending:
          return flixPatrolTrendingTvProvider;
        default:
          return flixPatrolTvProvider;
      }
    } else {
      switch (source) {
        case _RankSource.popular:
          return flixPatrolMoviesProvider;
        case _RankSource.nowPlaying:
          return flixPatrolNowPlayingMoviesProvider;
        case _RankSource.topRated:
          return flixPatrolTopRatedMoviesProvider;
        case _RankSource.upcoming:
          return flixPatrolUpcomingMoviesProvider;
        case _RankSource.trending:
          return flixPatrolTrendingMoviesProvider;
        default:
          return flixPatrolMoviesProvider;
      }
    }
  }

  void _setMovieMode(_RankSource mode) {
    if (mode == _movieMode) return;
    setState(() => _movieMode = mode);
  }

  void _setTvMode(_RankSource mode) {
    if (mode == _tvMode) return;
    setState(() => _tvMode = mode);
  }

  Future<void> _openEntry(TmdbRankEntry entry) async {
    // Tente de retrouver le même titre dans le catalogue de l'abonnement
    // actif pour permettre la lecture (sinon on reste sur le classement).
    final normalized = entry.title.trim().toLowerCase();
    final subscriptionId = ref.read(activeSubscriptionProvider)?.id;
    final parental = ref.read(contentFilterProvider);
    final categories = ref.read(vodCategoryFilterProvider);
    final listener = entry.isTv
        ? ref.listenManual(seriesCompactProvider, (_, __) {})
        : ref.listenManual(moviesCompactProvider, (_, __) {});
    try {
      if (entry.isTv) {
        final series = await ref.read(seriesCompactProvider.future);
        if (!mounted ||
            ref.read(activeSubscriptionProvider)?.id != subscriptionId ||
            !identical(ref.read(contentFilterProvider), parental) ||
            !identical(ref.read(vodCategoryFilterProvider), categories)) {
          return;
        }
        for (final item in series) {
          if (item.title.trim().toLowerCase() == normalized) {
            context.push(
              '/series/detail?id=${Uri.encodeComponent(item.id)}'
              '&title=${Uri.encodeComponent(item.title)}',
            );
            return;
          }
        }
      } else {
        final movies = await ref.read(moviesCompactProvider.future);
        if (!mounted ||
            ref.read(activeSubscriptionProvider)?.id != subscriptionId ||
            !identical(ref.read(contentFilterProvider), parental) ||
            !identical(ref.read(vodCategoryFilterProvider), categories)) {
          return;
        }
        for (final item in movies) {
          if (item.title.trim().toLowerCase() == normalized) {
            context.push('/vod/detail?id=${Uri.encodeComponent(item.id)}');
            return;
          }
        }
      }
    } catch (error) {
      LoggerService.instance.error(
        'Recherche du classement dans le catalogue : ${error.runtimeType}',
        tag: 'catalog',
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(AppLocalizations.of(context).detailUnavailable)),
        );
      }
      return;
    } finally {
      listener.close();
    }
    // Pas dans le catalogue : on affiche une fiche d'info TMDB légère.
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surface,
      isScrollControlled: true,
      builder: (_) => _RankEntrySheet(entry: entry),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text(
            l.browsePopularRankings,
            style: Theme.of(context)
                .textTheme
                .titleMedium
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
        ),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _buildRankList(
                  title: l.films,
                  isTv: false,
                  sources: _movieSources,
                  selected: _movieMode,
                  onSelected: _setMovieMode,
                ),
              ),
              Expanded(
                child: _buildRankList(
                  title: l.series,
                  isTv: true,
                  sources: _tvSources,
                  selected: _tvMode,
                  onSelected: _setTvMode,
                ),
              ),
            ],
          ),
        ),
        const _TmdbAttributionFooter(),
      ],
    );
  }

  Widget _buildRankList({
    required String title,
    required bool isTv,
    required List<_RankSource> sources,
    required _RankSource selected,
    required ValueChanged<_RankSource> onSelected,
  }) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final available = sources.where((s) => s.isAvailableFor(isTv)).toList();
    final provider = _providerFor(isTv, selected);
    final async = ref.watch(provider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: SectionHeader(
            icon: isTv ? Icons.tv : Icons.movie_outlined,
            title: title,
          ),
        ),
        const SizedBox(height: 4),
        SizedBox(
          height: 40,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            itemCount: available.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final src = available[index];
              final isSelected = src == selected;
              return TvFocus(
                onActivate: () => onSelected(src),
                child: Material(
                  color: isSelected
                      ? scheme.primary
                      : scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(999),
                  child: InkWell(
                    onTap: () => onSelected(src),
                    borderRadius: BorderRadius.circular(999),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      child: Text(
                        src.label(l),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: isSelected
                                  ? scheme.onPrimary
                                  : scheme.onSurface,
                            ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        Expanded(
          child: async.when(
            data: (entries) => entries.isEmpty
                ? EmptyState(
                    icon: Icons.leaderboard_outlined,
                    title: l.noRankings,
                    message: l.browseRankingsUnavailableHint,
                  )
                : FocusTraversalGroup(
                    policy: ReadingOrderTraversalPolicy(),
                    child: GridView.builder(
                      scrollCacheExtent: const ScrollCacheExtent.pixels(500),
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      addAutomaticKeepAlives: false,
                      gridDelegate: mediaCardGridDelegate(context,
                          childAspectRatio: 0.55),
                      itemCount: entries.length,
                      itemBuilder: (context, index) {
                        final entry = entries[index];
                        return _RankCard(
                          entry: entry,
                          rank: index + 1,
                          onOpen: () => _openEntry(entry),
                          autofocus: index == 0,
                        );
                      },
                    ),
                  ),
            loading: () => LoadingState(message: l.browseLoading),
            error: (err, _) => ErrorState(
              icon: isTv ? Icons.tv : Icons.movie_outlined,
              title: l.rankingsUnavailable,
              message: userFriendlyError(err),
              onRetry: () => ref.invalidate(provider),
            ),
          ),
        ),
      ],
    );
  }
}

/// Pied d'attribution exigée par TMDB.
class _TmdbAttributionFooter extends StatelessWidget {
  const _TmdbAttributionFooter();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = Theme.of(context).textTheme.labelSmall?.copyWith(
          color: scheme.onSurfaceVariant,
        );
    return Container(
      color: scheme.surfaceContainerLow,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
      child: Text(
        '${AppLocalizations.of(context).browsePopularRankings} · '
        '${AppLocalizations.of(context).browseTmdbData} — This product uses the '
        'TMDB API but is not endorsed or certified by TMDB.',
        textAlign: TextAlign.center,
        style: style,
      ),
    );
  }
}

enum _RankSource {
  popular('/movie/popular', '/tv/popular'),
  nowPlaying('/movie/now_playing', null),
  topRated('/movie/top_rated', '/tv/top_rated'),
  upcoming('/movie/upcoming', null),
  trending('/trending/movie/week', '/trending/tv/week'),
  onTheAir(null, '/tv/on_the_air'),
  airingToday(null, '/tv/airing_today');

  const _RankSource(this.moviePath, this.tvPath);
  final String? moviePath;
  final String? tvPath;

  String label(AppLocalizations l) => switch (this) {
        popular => l.browsePopular,
        nowPlaying => l.browseNowPlaying,
        topRated => l.browseTopRated,
        upcoming => l.browseUpcoming,
        trending => l.browseTrendingWeek,
        onTheAir => l.browseOnTheAir,
        airingToday => l.browseAiringToday,
      };

  String? pathFor(bool isTv) => isTv ? tvPath : moviePath;
  bool isAvailableFor(bool isTv) => pathFor(isTv) != null;
}

/// Carte d'un élément du classement, avec numéro de rang et note TMDB.
class _RankCard extends StatelessWidget {
  const _RankCard({
    required this.entry,
    required this.rank,
    required this.onOpen,
    this.autofocus = false,
  });

  final TmdbRankEntry entry;
  final int rank;
  final VoidCallback onOpen;
  final bool autofocus;

  Color _rankColor(ThemeData theme) {
    switch (rank) {
      case 1:
        return const Color(0xFFFFD700); // Or
      case 2:
        return const Color(0xFFC0C0C0); // Argent
      case 3:
        return const Color(0xFFCD7F32); // Bronze
      default:
        return theme.colorScheme.primary;
    }
  }

  @override
  Widget build(BuildContext context) {
    final rankColor = _rankColor(Theme.of(context));
    return TvFocus(
      autofocus: autofocus,
      onActivate: onOpen,
      child: MediaCard(
        titleOverlay: true,
        focusable: false,
        title: entry.title,
        posterUrl: entry.posterUrl,
        year: entry.year,
        // Catégorie retirée de la tuile (alignement chaînes).
        genre: '',
        rating: entry.rating,
        ageLabel: null,
        fallbackIcon: entry.isTv ? Icons.tv : Icons.movie_outlined,
        // `contain` : l'affiche ne déborde plus de la tuile.
        posterFit: BoxFit.contain,
        posterPadding: const EdgeInsets.all(6),
        onTap: onOpen,
        voteCount: entry.voteCount,
        overview: entry.overview,
        topBadge: Container(
          alignment: Alignment.center,
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: rankColor,
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.4),
                blurRadius: 6,
              ),
            ],
          ),
          child: Text(
            '$rank',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  color: Colors.black,
                  fontWeight: FontWeight.w900,
                ),
          ),
        ),
      ),
    );
  }
}

/// Fiche d'information légère pour un élément du classement non présent
/// dans le catalogue de l'abonnement actif.
class _RankEntrySheet extends StatelessWidget {
  const _RankEntrySheet({required this.entry});

  final TmdbRankEntry entry;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: SizedBox(
                      width: 110,
                      height: 165,
                      child: entry.posterUrl.isNotEmpty
                          ? OrbitCachedImage(
                              imageUrl: entry.posterUrl,
                              fit: BoxFit.cover,
                              errorWidget: (_, __, ___) => Icon(
                                entry.isTv ? Icons.tv : Icons.movie_outlined,
                                color: scheme.primary,
                              ),
                            )
                          : Icon(
                              entry.isTv ? Icons.tv : Icons.movie_outlined,
                              color: scheme.primary,
                            ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          entry.title,
                          style: textTheme.titleLarge
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            if (entry.year > 0)
                              _infoChip(context, '${entry.year}'),
                            _infoChip(
                              context,
                              '★ ${entry.rating.toStringAsFixed(1)}',
                            ),
                            _infoChip(
                              context,
                              '${_formatCount(entry.voteCount)} votes',
                            ),
                            _infoChip(
                              context,
                              entry.isTv
                                  ? l.browseSeriesType
                                  : l.actorCreditFilm,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (entry.overview.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text(
                  l.browseSynopsis,
                  style: textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Text(
                  entry.overview,
                  style: textTheme.bodyMedium
                      ?.copyWith(color: scheme.onSurfaceVariant, height: 1.4),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _infoChip(BuildContext context, String label) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
      ),
    );
  }

  static String _formatCount(int count) {
    if (count >= 1000000) {
      return '${(count / 1000000).toStringAsFixed(1)}M';
    } else if (count >= 1000) {
      return '${(count / 1000).toStringAsFixed(1)}k';
    }
    return '$count';
  }
}

/// Rail horizontal des catégories fusionnées films + séries, affiché sous la
/// grille « Récemment » pour parcourir toutes les catégories.
class _UniversalCategoryRail extends StatelessWidget {
  const _UniversalCategoryRail({
    required this.categories,
    required this.onSelected,
  });

  final List<MediaCategory> categories;
  final ValueChanged<MediaCategory> onSelected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      color: scheme.surfaceContainerLow,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.category_outlined, size: 18, color: scheme.primary),
              const SizedBox(width: 6),
              Text(
                AppLocalizations.of(context).browseExploreCategories,
                style: Theme.of(context)
                    .textTheme
                    .labelLarge
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 44,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: categories.length,
              separatorBuilder: (context, index) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final cat = categories[index];
                return TvFocus(
                  onActivate: () => onSelected(cat),
                  child: Material(
                    color: scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(999),
                    child: InkWell(
                      onTap: () => onSelected(cat),
                      borderRadius: BorderRadius.circular(999),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        constraints: const BoxConstraints(maxWidth: 220),
                        child: Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(text: cat.name),
                              if (cat.count > 0)
                                TextSpan(
                                  text: ' (${cat.count})',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                            ],
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context)
                              .textTheme
                              .labelLarge
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
