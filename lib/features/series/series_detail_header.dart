part of 'series_detail_screen.dart';

class _SeriesHeader extends ConsumerWidget {
  const _SeriesHeader({
    required this.series,
    required this.baseSeries,
    required this.l,
    this.offline = false,
  });

  final SeriesDetail series;
  final Series baseSeries;
  final AppLocalizations l;
  final bool offline;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final metaParts = <String>[
      if (series.year > 0) '${series.year}',
      if (series.runtime > 0) l.seriesRuntimePerEpisode(series.runtime),
      if (series.genre.isNotEmpty) series.genre,
      if (series.rating > 0) '★ ${series.rating.toStringAsFixed(1)}',
    ];
    final meta = metaParts.join('  •  ');

    final extraMetaParts = <String>[
      if (series.status.isNotEmpty) _statusLabel(l, series.status),
      if (series.networks.isNotEmpty)
        l.seriesNetwork(series.networks.join(', ')),
      if (series.firstAirDate.isNotEmpty)
        l.seriesFirstAired(_formatDate(context, series.firstAirDate)),
      if (series.numberOfSeasons > 0)
        l.seriesSeasonsCount(series.numberOfSeasons),
      if (series.numberOfEpisodes > 0) l.episodesCount(series.numberOfEpisodes),
    ];
    final extraMeta = extraMetaParts.join('  •  ');

    // Mots-clés (ou genres à défaut) : sur grand écran ils occupent la zone
    // libre à droite des infos, comme sur la fiche film.
    final keywordsTitle =
        series.keywords.isNotEmpty ? l.detailKeywords : l.detailGenres;
    final keywordItems = keywordPanelItems(series.keywords, series.genre);
    // Favori : posé au-dessus des mots-clés (plus de barre d'application).
    final Widget? panelActions = offline
        ? null
        : FavoriteToggle(
            entry: FavoriteEntry(
              type: ContentType.series,
              id: baseSeries.id,
              title: baseSeries.title,
              posterUrl: baseSeries.coverUrl,
              subtitle: baseSeries.genre,
              streamUrl: baseSeries.episodes.isNotEmpty
                  ? baseSeries.episodes.first.streamUrl
                  : '',
            ),
          );
    final hasPanel = keywordItems.isNotEmpty || panelActions != null;
    final keywordsBeside = hasPanel && MediaQuery.sizeOf(context).width >= 900;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: GestureDetector(
                  // Pression longue sur la série = « retour en arrière » :
                  // propose de tout retirer des déjà vus.
                  onLongPress: () => _confirmResetSeries(context, ref),
                  child: SizedBox(
                    width: 112,
                    height: 168,
                    child: series.coverUrl.isNotEmpty
                        ? OrbitCachedImage(
                            imageUrl: series.coverUrl,
                            fit: BoxFit.cover,
                            placeholder: (_, __) =>
                                Icon(Icons.tv, color: scheme.primary),
                            errorWidget: (_, __, ___) =>
                                Icon(Icons.tv, color: scheme.primary),
                          )
                        : Icon(Icons.tv, color: scheme.primary),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      series.title,
                      style: textTheme.titleLarge
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    if (meta.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        meta,
                        style: textTheme.bodySmall
                            ?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                    if (extraMeta.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        extraMeta,
                        style: textTheme.bodySmall
                            ?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                    if (series.pegiLabel != null) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.primary,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          series.pegiLabel!,
                          style: textTheme.labelSmall?.copyWith(
                            color: scheme.onPrimary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                    // Source des données : simple mention, pas un bouton
                    if (series.dataSource != 'xtream') ...[
                      const SizedBox(height: 8),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            series.aiGenerated
                                ? Icons.psychology_outlined
                                : Icons.data_usage_outlined,
                            size: 14,
                            color: scheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              series.aiGenerated
                                  ? l.detailAiData
                                  : l.detailSourceData(
                                      series.dataSource.toUpperCase(),
                                    ),
                              style: textTheme.labelMedium?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              if (keywordsBeside) ...[
                const SizedBox(width: 24),
                SizedBox(
                  width: 340,
                  child: KeywordsPanel(
                    title: keywordsTitle,
                    items: keywordItems,
                    actions: panelActions,
                  ),
                ),
              ],
            ],
          ),
          if (series.description.isNotEmpty && offline)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(series.description),
            )
          else if (series.description.isNotEmpty)
            // Synopsis traduit si la source n'est pas en français. `isSeries`
            // aiguille la résolution TMDB vers `/search/tv` + `/tv/{id}` : le
            // chemin film ne trouvait rien et les synopsis restaient en anglais.
            TranslatedSynopsisView(
              title: series.title,
              rawSynopsis: series.description,
              isSeries: true,
              originalLanguageCode: series.originalLanguage,
            ),
          // Écran étroit : mots-clés et favori sous le synopsis
          if (hasPanel && !keywordsBeside) ...[
            const SizedBox(height: 12),
            KeywordsPanel(
              title: keywordsTitle,
              items: keywordItems,
              actions: panelActions,
            ),
          ],
          // Cast principal (compact)
          const SizedBox(height: 12),
          if (series.cast.isNotEmpty)
            ExcludeFocus(
              excluding: offline,
              child: IgnorePointer(
                ignoring: offline,
                child: CompactCastCarousel(
                  actors: series.cast,
                  title: l.mainCast,
                  maxVisible: 8,
                  onActorTap: offline
                      ? null
                      : (actor) => context.pushDetail('/actor/detail', extra: actor),
                ),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Wrap(
                spacing: 16,
                runSpacing: 4,
                children: [
                  Text(
                    l.mainCast,
                    style: textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    l.detailUnavailableValue,
                    style: textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _confirmResetSeries(BuildContext context, WidgetRef ref) async {
    final l = AppLocalizations.of(context);
    final seen = ref
        .read(watchedEpisodesProvider.notifier)
        .countForSeries(baseSeries.id);
    if (seen == 0) return;

    final cancelFocus = FocusNode();
    final confirmFocus = FocusNode();

    void requestFocus(FocusNode focus) {
      if (context.mounted) {
        FocusScope.of(context).requestFocus(focus);
      }
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l.removeFromWatchedConfirm),
        content: Text(
          l.seriesResetWatchedBody(seen, baseSeries.title),
        ),
        actions: [
          Focus(
            focusNode: cancelFocus,
            onKeyEvent: (node, event) {
              if (event is KeyDownEvent &&
                  (event.logicalKey == LogicalKeyboardKey.enter ||
                      event.logicalKey == LogicalKeyboardKey.select ||
                      event.logicalKey == LogicalKeyboardKey.gameButtonA)) {
                Navigator.of(dialogContext).pop(false);
                return KeyEventResult.handled;
              }
              if (event is KeyDownEvent &&
                  (event.logicalKey == LogicalKeyboardKey.arrowRight ||
                      event.logicalKey == LogicalKeyboardKey.arrowLeft)) {
                requestFocus(confirmFocus);
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(AppLocalizations.of(context).cancel),
            ),
          ),
          Focus(
            focusNode: confirmFocus,
            onKeyEvent: (node, event) {
              if (event is KeyDownEvent &&
                  (event.logicalKey == LogicalKeyboardKey.enter ||
                      event.logicalKey == LogicalKeyboardKey.select ||
                      event.logicalKey == LogicalKeyboardKey.gameButtonA)) {
                Navigator.of(dialogContext).pop(true);
                return KeyEventResult.handled;
              }
              if (event is KeyDownEvent &&
                  (event.logicalKey == LogicalKeyboardKey.arrowRight ||
                      event.logicalKey == LogicalKeyboardKey.arrowLeft)) {
                requestFocus(cancelFocus);
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(l.removeAll),
            ),
          ),
        ],
      ),
    );
    cancelFocus.dispose();
    confirmFocus.dispose();

    if (confirmed != true) return;
    await ref
        .read(watchedEpisodesProvider.notifier)
        .clearForSeries(baseSeries.id);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            l.seriesResetWatchedDone(baseSeries.title),
          ),
          duration: const Duration(milliseconds: 1200),
        ),
      );
  }

  /// Statut TMDB / TVMaze traduit ; une valeur inconnue est affichée telle quelle.
  static String _statusLabel(AppLocalizations l, String status) {
    switch (status.trim().toLowerCase()) {
      case 'running':
      case 'returning series':
        return l.seriesStatusRunning;
      case 'ended':
        return l.seriesStatusEnded;
      case 'canceled':
      case 'cancelled':
        return l.seriesStatusCanceled;
      case 'in production':
      case 'planned':
      case 'pilot':
      case 'in development':
      case 'to be determined':
        return l.seriesStatusPlanned;
      default:
        return status;
    }
  }

  String _formatDate(BuildContext context, String dateStr) {
    if (dateStr.isEmpty) return dateStr;
    final result = safeSync(
      () {
        final date = DateTime.parse(dateStr);
        return MaterialLocalizations.of(context).formatShortDate(date);
      },
      context: '_formatDate',
      fallbackValue: dateStr,
    );
    return result.getOrElse(dateStr);
  }
}

const Color _watchedGreen = Color(0xFF66BB6A);
