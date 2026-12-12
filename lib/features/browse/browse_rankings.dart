part of 'browse_screen.dart';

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
              content: Text(AppLocalizations.of(context).detailUnavailable),),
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
                      cacheExtent: 500,
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      addAutomaticKeepAlives: false,
                      gridDelegate: mediaCardGridDelegate(context,
                          childAspectRatio: 0.55,),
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
