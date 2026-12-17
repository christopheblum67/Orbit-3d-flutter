part of 'series_screen.dart';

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
