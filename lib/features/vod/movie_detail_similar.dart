part of 'movie_detail_screen.dart';

/// Section réutilisable pour afficher films similaires / recommandations TMDB
class _SimilarSection extends ConsumerWidget {
  const _SimilarSection({
    required this.title,
    required this.async,
    required this.onTap,
    this.emptyMessage,
    this.errorMessage,
    this.onRetry,
  });

  final String title;
  final AsyncValue<List<TmdbRankEntry>> async;
  final void Function(TmdbRankEntry) onTap;
  final String? emptyMessage;
  final String? errorMessage;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;

    return async.when(
      data: (list) {
        if (list.isEmpty && emptyMessage == null) {
          return const SizedBox.shrink();
        }
        final shown = list.take(12).toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style:
                  textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            if (list.isEmpty)
              Text(emptyMessage!)
            else
              SizedBox(
                height: 304,
                child: DirectionalFocusBoundary(
                  lockedAxis: Axis.horizontal,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    // Marge verticale : la carte ciblée grossit sans être rognée.
                    padding: const EdgeInsets.symmetric(
                        horizontal: 4, vertical: 12,),
                    itemCount: shown.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 12),
                    itemBuilder: (context, index) {
                      final entry = shown[index];
                      return _SimilarCard(
                        entry: entry,
                        onTap: () => onTap(entry),
                      );
                    },
                  ),
                ),
              ),
          ],
        );
      },
      loading: () => const SizedBox(
        height: 304,
        child: Center(child: OrbitDelayedLoadingIndicator()),
      ),
      error: (_, __) => errorMessage == null
          ? const SizedBox.shrink()
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                Text(errorMessage!),
                if (onRetry != null)
                  TextButton(
                    onPressed: onRetry,
                    child: Text(AppLocalizations.of(context).retry),
                  ),
              ],
            ),
    );
  }
}

/// Section de repli « Films similaires » alimentée par le catalogue local
/// compact, utilisée quand TMDB n'est pas disponible.
class _LocalSimilarSection extends StatelessWidget {
  const _LocalSimilarSection({
    required this.title,
    required this.async,
    required this.onTap,
  });

  final String title;
  final AsyncValue<List<MovieCompact>> async;
  final void Function(MovieCompact) onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;

    return async.when(
      skipLoadingOnRefresh: false,
      skipLoadingOnReload: false,
      data: (list) {
        if (list.isEmpty) return const SizedBox.shrink();
        final shown = list.take(12).toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style:
                  textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 304,
              child: DirectionalFocusBoundary(
                lockedAxis: Axis.horizontal,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(
                      horizontal: 4, vertical: 12,),
                  itemCount: shown.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 12),
                  itemBuilder: (context, index) {
                    final item = shown[index];
                    return TvFocus(
                      onActivate: () => onTap(item),
                      child: GestureDetector(
                        onTap: () => onTap(item),
                        child: SizedBox(
                          width: 130,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(12),
                                child: item.posterUrl.isNotEmpty
                                    ? OrbitCachedImage(
                                        imageUrl: item.posterUrl,
                                        width: 130,
                                        height: 195,
                                        fit: BoxFit.cover,
                                        placeholder: (_, __) => Container(
                                          color: scheme.surfaceContainerHighest,
                                          child: Icon(
                                            Icons.movie_outlined,
                                            color: scheme.primary,
                                          ),
                                        ),
                                        errorWidget: (_, __, ___) => Container(
                                          color: scheme.surfaceContainerHighest,
                                          child: Icon(
                                            Icons.movie_outlined,
                                            color: scheme.primary,
                                          ),
                                        ),
                                      )
                                    : Container(
                                        width: 130,
                                        height: 195,
                                        color: scheme.surfaceContainerHighest,
                                        child: Icon(
                                          Icons.movie_outlined,
                                          color: scheme.primary,
                                          size: 44,
                                        ),
                                      ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                item.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.titleSmall
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                [
                                  if (item.year > 0) '${item.year}',
                                  if (item.genre.isNotEmpty) item.genre,
                                ].join('  •  '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.bodySmall
                                    ?.copyWith(color: scheme.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        );
      },
      loading: () => const SizedBox(
        height: 304,
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (_, __) => const SizedBox.shrink(),
    );
  }
}

class _SimilarCard extends StatelessWidget {
  const _SimilarCard({required this.entry, required this.onTap});

  final TmdbRankEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return TvFocus(
      onActivate: onTap,
      child: GestureDetector(
        onTap: onTap,
        child: SizedBox(
          width: 130,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: entry.posterUrl.isNotEmpty
                    ? OrbitCachedImage(
                        imageUrl: entry.posterUrl,
                        width: 130,
                        height: 195,
                        fit: BoxFit.cover,
                        placeholder: (_, __) => _placeholder(scheme),
                        errorWidget: (_, __, ___) => _placeholder(scheme),
                      )
                    : _placeholder(scheme),
              ),
              const SizedBox(height: 8),
              Text(
                entry.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style:
                    textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 2),
              Row(
                children: [
                  const Icon(Icons.star, size: 12, color: Colors.amber),
                  const SizedBox(width: 3),
                  Text(
                    entry.rating > 0 ? entry.rating.toStringAsFixed(1) : '—',
                    style: textTheme.bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                  if (entry.year > 0) ...[
                    const SizedBox(width: 8),
                    Text(
                      '${entry.year}',
                      style: textTheme.bodySmall
                          ?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _placeholder(ColorScheme scheme) => Container(
        width: 130,
        height: 195,
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(Icons.movie_outlined, color: scheme.primary, size: 44),
      );
}

/// Bottom sheet d'infos TMDB pour une entrée similaire/recommandation
/// non trouvée dans le catalogue local.
class _SimilarEntrySheet extends StatelessWidget {
  const _SimilarEntrySheet({required this.entry});

  final TmdbRankEntry entry;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return DraggableScrollableSheet(
      initialChildSize: 0.6,
      minChildSize: 0.4,
      maxChildSize: 0.9,
      expand: false,
      builder: (context, scrollController) {
        return SingleChildScrollView(
          controller: scrollController,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: scheme.onSurfaceVariant.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              if (entry.posterUrl.isNotEmpty) ...[
                Center(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: OrbitCachedImage(
                      imageUrl: entry.posterUrl,
                      width: 180,
                      height: 270,
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
              ],
              Text(
                entry.title,
                style: textTheme.headlineSmall
                    ?.copyWith(fontWeight: FontWeight.w800),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (entry.year > 0) Text('${entry.year}'),
                  if (entry.year > 0 && entry.genreIds.isNotEmpty)
                    const Text(' • '),
                  if (entry.genreIds.isNotEmpty)
                    Text(
                      entry.genreIds.take(3).map(_genreName).join(', '),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.star, size: 16, color: Colors.amber),
                  const SizedBox(width: 4),
                  Text(
                    entry.rating > 0 ? entry.rating.toStringAsFixed(1) : '—',
                    style: textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(width: 16),
                  if (entry.voteCount > 0)
                    Text(
                      l.votesCount(entry.voteCount),
                      style: textTheme.bodySmall
                          ?.copyWith(color: scheme.onSurfaceVariant),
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
                const SizedBox(height: 8),
                Text(
                  entry.overview,
                  style: textTheme.bodyMedium
                      ?.copyWith(color: scheme.onSurfaceVariant, height: 1.4),
                ),
              ],
              const SizedBox(height: 24),
              Center(
                child: Text(l.notAvailableInCatalog),
              ),
              const SizedBox(height: 16),
            ],
          ),
        );
      },
    );
  }

  String _genreName(int id) {
    const map = {
      28: 'Action',
      12: 'Aventure',
      16: 'Animation',
      35: 'Comédie',
      80: 'Crime',
      99: 'Documentaire',
      18: 'Drame',
      10751: 'Familial',
      14: 'Fantastique',
      36: 'Histoire',
      27: 'Horreur',
      10402: 'Musique',
      9648: 'Mystère',
      10749: 'Romance',
      878: 'Science-Fiction',
      10770: 'Téléfilm',
      53: 'Thriller',
      10752: 'Guerre',
      37: 'Western',
    };
    return map[id] ?? 'Genre $id';
  }
}

/// Bouton pour afficher/masquer l'équipe technique dans un bottom sheet.
class _CrewToggleButton extends ConsumerStatefulWidget {
  const _CrewToggleButton({required this.crew});
  final List<CrewMember> crew;

  @override
  ConsumerState<_CrewToggleButton> createState() => _CrewToggleButtonState();
}

class _CrewToggleButtonState extends ConsumerState<_CrewToggleButton> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TvFocus(
          onActivate: () => setState(() => _expanded = !_expanded),
          child: OutlinedButton.icon(
            onPressed: () => setState(() => _expanded = !_expanded),
            icon: Icon(_expanded ? Icons.expand_less : Icons.expand_more),
            label: Text(
              _expanded ? l.detailHideCrew : l.detailShowCrew,
              style:
                  textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
            ),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(44),
              side: BorderSide(color: scheme.outlineVariant),
            ),
          ),
        ),
        AnimatedCrossFade(
          firstChild: const SizedBox.shrink(),
          secondChild: Padding(
            padding: const EdgeInsets.only(top: 12),
            child: CrewSection(crew: widget.crew),
          ),
          crossFadeState:
              _expanded ? CrossFadeState.showSecond : CrossFadeState.showFirst,
          duration: const Duration(milliseconds: 300),
        ),
      ],
    );
  }
}
