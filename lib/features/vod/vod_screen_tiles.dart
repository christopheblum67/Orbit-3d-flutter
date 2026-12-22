part of 'vod_screen.dart';

class _VodPosterFallback extends ConsumerWidget {
  const _VodPosterFallback({
    required this.movie,
    required this.enrichment,
    required this.fallback,
  });

  final Movie movie;
  final TmdbRankEntry? enrichment;
  final Widget fallback;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final xtream = ref.watch(movieXtreamPosterProvider(movie));
    Widget tmdb() => _VodTmdbPoster(
          movie: movie,
          enrichment: enrichment,
          fallback: fallback,
        );
    return xtream.when(
      loading: () => fallback,
      error: (error, stack) {
        logDiag('Recherche d’affiche Xtream indisponible.');
        return tmdb();
      },
      data: (url) {
        if (url == null || url.isEmpty || url == movie.posterUrl) return tmdb();
        return OrbitCachedImage(
          imageUrl: url,
          fit: BoxFit.contain,
          placeholder: (_, __) => fallback,
          errorWidget: (_, __, ___) => tmdb(),
        );
      },
    );
  }
}

class _VodTmdbPoster extends ConsumerWidget {
  const _VodTmdbPoster({
    required this.movie,
    required this.enrichment,
    required this.fallback,
  });

  final Movie movie;
  final TmdbRankEntry? enrichment;
  final Widget fallback;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final existing = enrichment?.posterUrl ?? '';
    if (existing.isNotEmpty && existing != movie.posterUrl) {
      return _image(existing);
    }
    return ref.watch(movieTmdbPosterProvider(movie)).when(
          loading: () => fallback,
          error: (_, __) {
            logDiag('Recherche d’affiche TMDB indisponible.');
            return fallback;
          },
          data: (url) => url == null || url.isEmpty || url == movie.posterUrl
              ? fallback
              : _image(url),
        );
  }

  Widget _image(String url) => OrbitCachedImage(
        imageUrl: url,
        fit: BoxFit.contain,
        placeholder: (_, __) => fallback,
        errorWidget: (_, __, ___) => fallback,
      );
}

/// Tuile VOD : résout le **vrai genre** du film (TMDB) pour le badge d'affinité.
///
/// Le catalogue VOD ne porte pas le genre réel (Xtream ne l'expose pas dans
/// `get_vod_streams` : l'app y met le nom de catégorie). Un film rangé dans
/// « Récents » ne matcherait donc aucun genre favori et tomberait à 3 %. On
/// extrait la tuile dans un [ConsumerWidget] pour observer proprement
/// [movieRealGenreProvider] (un `ref.watch` dans un `itemBuilder` s'exécuterait
/// hors du build du widget parent).
class _VodTile extends ConsumerWidget {
  const _VodTile({
    super.key,
    required this.movie,
    required this.isRecentCategory,
    required this.enrichment,
    required this.affinity,
    required this.highlightTitle,
    required this.cachedGenre,
    required this.onGenreResolved,
    this.slowTmdbFallback = false,
    this.onFocusChange,
  });

  /// Notifie les changements de focus de la tuile (préchauffage de la fiche).
  final void Function(bool focused)? onFocusChange;

  /// Les premières tuiles d'une catégorie basculent sur l'affiche TMDB si la
  /// jaquette du fournisseur tarde.
  final bool slowTmdbFallback;

  final Movie movie;
  final bool isRecentCategory;
  final TmdbRankEntry? enrichment;
  final ProfileAffinityScorer? affinity;
  final bool highlightTitle;
  final String cachedGenre;
  final void Function(MovieGenreQuery, String) onGenreResolved;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final watch = Stopwatch()..start();
    final tile = _buildTile(context, ref);
    if (watch.elapsedMilliseconds >= 30) {
      logDiag('BUILD _VodTile ms=${watch.elapsedMilliseconds} id=${movie.id}');
    }
    return tile;
  }

  Widget _buildTile(BuildContext context, WidgetRef ref) {
    final query = MovieGenreQuery(
      id: movie.id,
      title: movie.title,
      year: movie.year,
      catalogGenre: movie.genre,
    );
    final genreProvider = movieRealGenreProvider(query);
    ref.listen(genreProvider, (previous, next) {
      final genre = next.value;
      if (genre != null) onGenreResolved(query, genre);
    });
    final realGenre = ref.watch(genreProvider).value ??
        (cachedGenre.isNotEmpty ? cachedGenre : null);
    final scoringMovie = (realGenre != null && realGenre != movie.genre)
        ? movie.copyWith(genre: realGenre)
        : movie;

    void onOpen() => context.push('/vod/detail', extra: movie);

    void onLongPress() {
      if (isRecentCategory) {
        showRecentActions(
          context,
          ref,
          FavoriteEntry(
            type: ContentType.vod,
            id: movie.id,
            title: movie.title,
            posterUrl: movie.posterUrl,
            subtitle: movie.year > 0 ? '${movie.year}' : movie.genre,
            streamUrl: movie.streamUrl,
          ),
        );
        return;
      }
      final notifier = ref.read(favoritesProvider.notifier);
      final wasFavorite = notifier.isFavorite(ContentType.vod, movie.id);
      notifier.toggle(
        FavoriteEntry(
          type: ContentType.vod,
          id: movie.id,
          title: movie.title,
          posterUrl: movie.posterUrl,
          subtitle: movie.year > 0 ? '${movie.year}' : movie.genre,
          streamUrl: movie.streamUrl,
        ),
      );
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              wasFavorite
                  ? AppLocalizations.of(context)
                      .removedFromFavorites(movie.title)
                  : AppLocalizations.of(context).addedToFavorites(movie.title),
            ),
            duration: const Duration(milliseconds: 1500),
          ),
        );
    }

    return TvFocus(
      onActivate: onOpen,
      onFocusChange: onFocusChange,
      onLongPress: isRecentCategory ? onLongPress : null,
      fillFocusBackground: true,
      child: MediaCard(
        titleOverlay: true,
        ratingAboveAffinity: true,
        title: movie.title,
        highlightTitle: highlightTitle,
        posterUrl: movie.posterUrl,
        posterFallbackBuilder: (context, fallback) => _VodPosterFallback(
          movie: movie,
          enrichment: enrichment,
          fallback: fallback,
        ),
        slowPosterBuilder: !slowTmdbFallback
            ? null
            : (context, fallback) => _VodTmdbPoster(
                  movie: movie,
                  enrichment: enrichment,
                  fallback: fallback,
                ),
        year: movie.year > 0 ? movie.year : (enrichment?.year ?? 0),
        // Catégorie retirée de la tuile (comme sur les chaînes) : l'année et la
        // note suffisent, la ligne reste lisible.
        genre: '',
        rating: movie.rating > 0 ? movie.rating : (enrichment?.rating ?? 0),
        ageLabel: movie.pegiLabel,
        fallbackIcon: Icons.movie_outlined,
        // `contain` : l'affiche ne déborde plus de la tuile.
        posterFit: BoxFit.contain,
        posterPadding: const EdgeInsets.all(6),
        // Affinité personnelle du profil courant, calculée sur le genre réel.
        matchPercent: affinity?.percentForMovie(scoringMovie),
        voteCount: enrichment?.voteCount,
        overview: enrichment?.overview,
        favoriteOverlay: FavoriteToggle.overlay(
          entry: FavoriteEntry(
            type: ContentType.vod,
            id: movie.id,
            title: movie.title,
            posterUrl: movie.posterUrl,
            subtitle: movie.year > 0 ? '${movie.year}' : movie.genre,
            streamUrl: movie.streamUrl,
          ),
        ),
        focusable: false,
        showYear: false,
        titleFontSize: 11,
        onTap: onOpen,
        onLongPress: onLongPress,
        isNew: movie.isNew,
      ),
    );
  }
}
