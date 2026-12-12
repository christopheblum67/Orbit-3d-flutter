import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:orbit_3d_flutter/core/navigation/detail_stack_guard.dart';
import 'package:orbit_3d_flutter/core/widgets/directional_focus_boundary.dart';
import 'package:orbit_3d_flutter/core/widgets/orbit_cached_image.dart';
import 'package:orbit_3d_flutter/core/widgets/orbit_loading_cinematic.dart';
import 'package:orbit_3d_flutter/features/vod/widgets/movie_playback_actions.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_scroll_to_top.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_focus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:orbit_3d_flutter/features/player/player_screen.dart';
import 'package:orbit_3d_flutter/models/movie.dart';
import 'package:orbit_3d_flutter/models/movie_compact.dart';
import 'package:orbit_3d_flutter/models/download.dart';
import 'package:orbit_3d_flutter/features/downloads/download_file.dart';
import 'package:orbit_3d_flutter/features/downloads/download_access.dart';
import 'package:orbit_3d_flutter/models/movie_detail.dart';
import 'package:orbit_3d_flutter/models/favorite_entry.dart';
import 'package:orbit_3d_flutter/models/tmdb_rank_entry.dart';
import 'package:orbit_3d_flutter/features/favorites/widgets/favorite_toggle.dart';
import 'package:orbit_3d_flutter/features/downloads/widgets/download_button.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/providers/advanced_settings_provider.dart';
import 'package:orbit_3d_flutter/core/utils/logger_service.dart';
import 'package:orbit_3d_flutter/providers/vod_category_filter_provider.dart';
import 'package:orbit_3d_flutter/core/utils/safe_async.dart';
import 'package:orbit_3d_flutter/core/widgets/cast_carousel.dart';
import 'package:orbit_3d_flutter/features/vod/widgets/crew_section.dart';
import 'package:orbit_3d_flutter/features/widgets/translated_synopsis_view.dart';
import 'package:orbit_3d_flutter/models/cast.dart';
import 'package:orbit_3d_flutter/services/playback_progress_service.dart';

/// Page intermédiaire d'un film VOD : toutes les infos enrichies (TMDB/TVmaze/OMDB/IA)
/// + bouton « Démarrer » et bouton « Reprendre » (si progression existe).
class MovieDetailScreen extends ConsumerStatefulWidget {
  const MovieDetailScreen({
    super.key,
    required this.movie,
    this.offlineDetail,
    this.offlineTask,
  });

  final Movie movie;
  final MovieDetail? offlineDetail;
  final DownloadTask? offlineTask;

  @override
  ConsumerState<MovieDetailScreen> createState() => _MovieDetailScreenState();
}

class _MovieDetailScreenState extends ConsumerState<MovieDetailScreen> {
  final _startFocus = FocusNode(debugLabel: 'Start movie');
  final _resumeFocus = FocusNode(debugLabel: 'Resume movie');
  bool _waitingForResumeFocus = false;
  bool _resumeFocusScheduled = false;

  @override
  void dispose() {
    _startFocus.dispose();
    _resumeFocus.dispose();
    super.dispose();
  }

  bool get _hasProgress {
    final profileId = ref.read(currentProfileProvider)?.id ?? '';
    final id = PlaybackProgressService.idForProfile(
      profileId,
      'movie-${widget.movie.id}',
    );
    return ref.read(playbackProgressServiceProvider).get(id)?.hasProgress ==
        true;
  }

  void _focusPlaybackButton(FocusNode target) {
    final targetContext = target.context;
    if (targetContext == null || !target.canRequestFocus) return;
    target.requestFocus();
    Scrollable.ensureVisible(
      targetContext,
      alignment: 0.5,
      duration: const Duration(milliseconds: 150),
    );
  }

  void _focusResumeIfReady() {
    if (!_waitingForResumeFocus ||
        _resumeFocusScheduled ||
        !mounted ||
        ModalRoute.of(context)?.isCurrent != true ||
        !_hasProgress) {
      return;
    }
    _resumeFocusScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _resumeFocusScheduled = false;
      if (mounted &&
          ModalRoute.of(context)?.isCurrent == true &&
          _waitingForResumeFocus &&
          _hasProgress &&
          _resumeFocus.context != null &&
          _resumeFocus.canRequestFocus) {
        _waitingForResumeFocus = false;
        _focusPlaybackButton(_resumeFocus);
      }
    });
  }

  bool _initialFocusDone = false;
  bool _initialFocusScheduled = false;

  /// Focus initial sur « Reprendre » (progression existante) ou « Démarrer »,
  /// dès que les boutons existent (le détail se charge après l'ouverture).
  void _focusInitialButton() {
    if (_initialFocusDone || _initialFocusScheduled || !mounted) return;
    _initialFocusScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _initialFocusScheduled = false;
      if (!mounted || _initialFocusDone) return;
      if (ModalRoute.of(context)?.isCurrent != true) return;
      final target = _hasProgress ? _resumeFocus : _startFocus;
      if (target.context == null || !target.canRequestFocus) return;
      _initialFocusDone = true;
      _focusPlaybackButton(target);
    });
  }

  void _onPlayerReturned() {
    if (!mounted) return;
    _waitingForResumeFocus = true;
    _focusResumeIfReady();
  }

  KeyEventResult _onHeaderKey(FocusNode node, KeyEvent event) {
    if ((event is KeyDownEvent || event is KeyRepeatEvent) &&
        event.logicalKey == LogicalKeyboardKey.arrowDown) {
      final target = _hasProgress ? _resumeFocus : _startFocus;
      if (target.context != null && target.canRequestFocus) {
        _focusPlaybackButton(target);
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(playbackProgressServiceProvider, (_, __) {
      _focusResumeIfReady();
    });
    final sourceMovie = widget.movie;
    final l = AppLocalizations.of(context);
    final detailAsync = widget.offlineDetail == null
        ? ref.watch(movieDetailProvider(sourceMovie))
        : AsyncData(widget.offlineDetail!);
    final detail = detailAsync.value;
    final movie = sourceMovie.isCatalogSummary && detail != null
        ? sourceMovie.copyWith(
            title: detail.title,
            description: detail.description,
            posterUrl: detail.posterUrl,
            year: detail.year,
            genre: detail.genre,
            director: detail.director,
            rating: detail.rating,
            pegi: detail.pegi,
            categoryId: detail.categoryId,
            streamId: detail.streamId.isNotEmpty
                ? detail.streamId
                : sourceMovie.streamId,
            containerExtension: detail.containerExtension.isNotEmpty
                ? detail.containerExtension
                : sourceMovie.containerExtension,
          )
        : sourceMovie;
    _focusResumeIfReady();
    _focusInitialButton();

    return Scaffold(
      appBar: AppBar(
        leading: context.canPop()
            ? Focus(
                canRequestFocus: false,
                onKeyEvent: _onHeaderKey,
                child: TvFocus(
                  autofocus: true,
                  onActivate: () => context.pop(),
                  child: IconButton(
                    icon: const Icon(Icons.arrow_back_rounded),
                    tooltip:
                        MaterialLocalizations.of(context).backButtonTooltip,
                    onPressed: () => context.pop(),
                  ),
                ),
              )
            : null,
        title: Text(movie.title.isEmpty ? 'Détail' : movie.title),
        actions: [
          Focus(
            canRequestFocus: !context.canPop(),
            autofocus: !context.canPop(),
            onKeyEvent: _onHeaderKey,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!sourceMovie.isCatalogSummary || detail != null)
                  FavoriteToggle(
                    entry: FavoriteEntry(
                      type: ContentType.vod,
                      id: movie.id,
                      title: movie.title,
                      posterUrl: movie.posterUrl,
                      subtitle: movie.year > 0 ? '${movie.year}' : '',
                      streamUrl: movie.streamUrl,
                    ),
                  ),
                if (widget.offlineTask == null &&
                    (!sourceMovie.isCatalogSummary || detail != null))
                  DownloadButton(
                    mediaItemId: movie.id,
                    title: movie.title,
                    streamUrl: movie.streamUrl,
                    posterUrl: movie.posterUrl,
                    contentType: 'vod',
                    movie: sourceMovie,
                  ),
              ],
            ),
          ),
        ],
      ),
      body: detailAsync.when(
        data: (detail) => TvScrollToTop(
          child: _MovieDetailContent(
            detail: detail,
            movie: movie,
            startFocus: _startFocus,
            resumeFocus: _resumeFocus,
            onPlayerReturned: _onPlayerReturned,
            offlineTask: widget.offlineTask,
          ),
        ),
        loading: () => const Center(child: OrbitDelayedLoadingIndicator()),
        error: (err, _) => Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.error_outline, size: 48, color: Colors.red),
              const SizedBox(height: 16),
              Text(l.errorLoading(err.toString())),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: () =>
                    ref.invalidate(movieDetailProvider(sourceMovie)),
                child: Text(l.retry),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MovieDetailContent extends ConsumerWidget {
  const _MovieDetailContent({
    required this.detail,
    required this.movie,
    required this.startFocus,
    required this.resumeFocus,
    required this.onPlayerReturned,
    this.offlineTask,
  });

  final MovieDetail detail;
  final Movie movie;
  final FocusNode startFocus;
  final FocusNode resumeFocus;
  final VoidCallback onPlayerReturned;
  final DownloadTask? offlineTask;

  String _progressId(String profileId) =>
      PlaybackProgressService.idForProfile(profileId, 'movie-${movie.id}');

  Future<void> _openPlayer(
    BuildContext context, {
    required String progressId,
    int? positionMs,
  }) async {
    if (offlineTask != null &&
        (!canOpenDownloadedContent(context, offlineTask!) ||
            !downloadedFileAvailable(context, offlineTask!))) {
      return;
    }
    final rating = detail.rating > 0 ? detail.rating : movie.rating;
    await context.push(
      '/player',
      extra: PlayerRouteData(
        streamUrl: offlineTask?.localPath ?? movie.streamUrl,
        isLocalFile: offlineTask != null,
        title: movie.title,
        progressId: progressId,
        initialPositionMs: positionMs,
        contentType: PlaybackContentType.vod,
        // Identifiant du film : permet au lecteur d'interroger le panel pour
        // découvrir les sous-titres publiés (inutilisable en live).
        vodId: movie.id,
        posterUrl:
            detail.posterUrl.isNotEmpty ? detail.posterUrl : movie.posterUrl,
        subtitle: movie.year > 0 ? '${movie.year}' : '',
        rating: rating > 0 ? rating : null,
        genre: detail.genre.isNotEmpty
            ? detail.genre
            : (movie.genre.isNotEmpty ? movie.genre : null),
        year: detail.year > 0 ? detail.year : movie.year,
        favorite: FavoriteEntry(
          type: ContentType.vod,
          id: movie.id,
          title: movie.title,
          posterUrl: movie.posterUrl,
          subtitle: movie.year > 0 ? '${movie.year}' : '',
          streamUrl: movie.streamUrl,
        ),
      ),
    );
    onPlayerReturned();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final progressId = _progressId(ref.watch(currentProfileProvider)?.id ?? '');
    final progress = ref.watch(playbackProgressServiceProvider).get(progressId);
    final hasProgress = progress?.hasProgress ?? false;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    // TMDB Similar / Recommendations
    final similarAsync = offlineTask == null && detail.tmdbId > 0
        ? ref.watch(tmdbSimilarMoviesProvider(detail.tmdbId))
        : null;
    final recommendationsAsync = offlineTask == null && detail.tmdbId > 0
        ? ref.watch(tmdbMovieRecommendationsProvider(detail.tmdbId))
        : null;
    // Sans identifiant TMDB, la section resterait invisible : on propose un
    // repli sur le catalogue local (même genre), calculé une seule fois.
    final localArgs = (excludeId: movie.id, genre: detail.genre);
    final localSimilarAsync = offlineTask == null &&
            detail.tmdbId <= 0 &&
            detail.genre.trim().isNotEmpty
        ? ref.watch(localSimilarMoviesProvider(localArgs))
        : null;

    final metaParts = <String>[
      if (detail.year > 0) '${detail.year}',
      if (detail.runtime > 0) '${detail.runtime} min',
      if (detail.genre.isNotEmpty) detail.genre,
      if (detail.rating > 0) '★ ${detail.rating.toStringAsFixed(1)}',
      if (detail.voteCount > 0) '${detail.voteCount} votes',
    ];
    final meta = metaParts.join('  •  ');

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: Poster + Titre + Métadonnées
          // (Le backdrop hero en tête a été retiré : affichage redondant qui
          //  ne servait qu'à « répéter » le film et gonflait inutilement le scroll
          //  vertical de la fiche.)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: SizedBox(
                  width: 140,
                  height: 210,
                  child: detail.posterUrl.isNotEmpty
                      ? OrbitCachedImage(
                          imageUrl: detail.posterUrl,
                          fit: BoxFit.cover,
                          placeholder: (_, __) => Icon(
                            Icons.movie_outlined,
                            color: scheme.primary,
                          ),
                          errorWidget: (_, __, ___) => Icon(
                            Icons.movie_outlined,
                            color: scheme.primary,
                          ),
                        )
                      : Icon(Icons.movie_outlined, color: scheme.primary),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      detail.title,
                      style: textTheme.titleLarge
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    if (detail.tagline != null &&
                        detail.tagline!.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        detail.tagline!,
                        style: textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ],
                    if (meta.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        meta,
                        style: textTheme.bodyMedium
                            ?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                    if (detail.director.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          const Icon(
                            Icons.person_outline,
                            size: 16,
                            color: Colors.grey,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              detail.director,
                              style: textTheme.bodySmall
                                  ?.copyWith(color: scheme.onSurfaceVariant),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ],
                    // Pays / Langues
                    if (detail.originCountry.isNotEmpty ||
                        detail.spokenLanguages.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          const Icon(
                            Icons.public_outlined,
                            size: 16,
                            color: Colors.grey,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              [
                                if (detail.originCountry.isNotEmpty)
                                  detail.originCountry.join(', '),
                                if (detail.spokenLanguages.isNotEmpty)
                                  detail.spokenLanguages.join(', '),
                              ].join('  •  '),
                              style: textTheme.bodySmall
                                  ?.copyWith(color: scheme.onSurfaceVariant),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ],
                    // Budget/Revenue si disponibles
                    if (detail.budget > 0 ||
                        detail.revenue > 0 ||
                        detail.productionCompanies.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          const Icon(
                            Icons.attach_money_outlined,
                            size: 16,
                            color: Colors.grey,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              [
                                if (detail.budget > 0)
                                  'Budget: ${_formatCurrency(detail.budget)}',
                                if (detail.revenue > 0)
                                  'Recettes: ${_formatCurrency(detail.revenue)}',
                                if (detail.productionCompanies.isNotEmpty)
                                  'Production: ${_companiesSummary(detail.productionCompanies)}',
                              ].join('  •  '),
                              style: textTheme.bodySmall
                                  ?.copyWith(color: scheme.onSurfaceVariant),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (detail.pegiLabel != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.primary,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          detail.pegiLabel!,
                          style: textTheme.labelSmall?.copyWith(
                            color: scheme.onPrimary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                    if (detail.pegiLabel == null &&
                        detail.certification != null &&
                        detail.certification!.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.primary,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          detail.certification!,
                          style: textTheme.labelSmall?.copyWith(
                            color: scheme.onPrimary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                    // Badge source de données
                    if (detail.dataSource != 'xtream') ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: _getSourceColor(detail.dataSource)
                              .withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: _getSourceColor(detail.dataSource)
                                .withValues(alpha: 0.3),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              detail.aiGenerated
                                  ? Icons.psychology_outlined
                                  : Icons.data_usage_outlined,
                              size: 12,
                              color: _getSourceColor(detail.dataSource),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              detail.aiGenerated
                                  ? l.detailAiData
                                  : l.detailSourceData(
                                      detail.dataSource.toUpperCase(),),
                              style: textTheme.labelSmall?.copyWith(
                                color: _getSourceColor(detail.dataSource),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          MoviePlaybackActions(
            startFocusNode: startFocus,
            resumeFocusNode: resumeFocus,
            autofocus: false,
            onStart: () => _openPlayer(context, progressId: progressId),
            onResume: hasProgress
                ? () => _openPlayer(
                      context,
                      progressId: progressId,
                      positionMs: progress!.positionMs,
                    )
                : null,
            onTrailer: detail.trailerUrl == null
                ? null
                : () => _launchTrailer(context, detail.trailerUrl!),
          ),
          if (hasProgress && progress != null && progress.durationMs > 0) ...[
            const SizedBox(height: 16),
            LinearProgressIndicator(value: progress.fraction),
            const SizedBox(height: 8),
            Text(
              l.episodeResumeAt(_formatDuration(progress.positionMs)),
              style:
                  textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
          // Synopsis (traduit si la source n'est pas en français)
          if (detail.description.isNotEmpty)
            if (offlineTask == null)
              TranslatedSynopsisView(
                title: detail.title,
                rawSynopsis: detail.description,
                originalLanguageCode: detail.originalLanguage,
              )
            else
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 20),
                  Text('Synopsis',
                      style: textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700),),
                  const SizedBox(height: 8),
                  Text(
                    detail.description,
                    style: textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
          // Mots-clés (ou genres en repli quand aucune métadonnée TMDB)
          if (detail.keywords.isNotEmpty ||
              (detail.keywords.isEmpty && detail.genre.trim().isNotEmpty)) ...[
            const SizedBox(height: 20),
            Text(
              detail.keywords.isNotEmpty ? l.detailKeywords : l.detailGenres,
              style:
                  textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: (detail.keywords.isNotEmpty
                      ? detail.keywords
                      : detail.genre
                          .split(RegExp(r'[,|/]'))
                          .map((g) => g.trim())
                          .where((g) => g.isNotEmpty)
                          .toList())
                  .take(15)
                  .map(
                    (kw) => Chip(
                      label: Text(kw),
                      labelStyle: textTheme.labelSmall,
                      backgroundColor: scheme.surfaceContainerHighest,
                      side: BorderSide.none,
                    ),
                  )
                  .toList(),
            ),
          ],
          // Distribution (Cast) - Carrousel horizontal
          const SizedBox(height: 24),
          if (detail.cast.isNotEmpty)
            CastCarousel(
              actors: detail.cast,
              autofocus: false,
              title: l.detailCast,
              maxVisible: 12,
              onActorTap: (actor) {
                context.pushDetail('/actor/detail', extra: actor);
              },
            )
          else
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Text(
                    l.detailCast,
                    style: textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    l.detailUnavailableValue,
                    style: textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 24),
          if (recommendationsAsync != null)
            _SimilarSection(
              title: l.tmdbMovieRecommendations,
              async: recommendationsAsync,
              onTap: (entry) => _openSimilarMovie(context, ref, entry),
              emptyMessage: l.tmdbRecommendationsEmpty,
              errorMessage: l.tmdbRecommendationsError,
              onRetry: () => ref
                  .invalidate(tmdbMovieRecommendationsProvider(detail.tmdbId)),
            )
          else
            Text(l.tmdbRecommendationsUnavailable),
          // Équipe technique (Crew) - dépliable via bouton
          if (detail.crew.isNotEmpty) ...[
            const SizedBox(height: 24),
            _CrewToggleButton(crew: detail.crew),
          ],
          // Films similaires TMDB
          if (similarAsync != null) ...[
            const SizedBox(height: 24),
            _SimilarSection(
              title: l.similarMovies,
              async: similarAsync,
              onTap: (entry) => _openSimilarMovie(context, ref, entry),
            ),
          ],
          // Films du même genre (repli local sans TMDB)
          if (localSimilarAsync != null) ...[
            const SizedBox(height: 24),
            _LocalSimilarSection(
              title: l.similarMovies,
              async: localSimilarAsync,
              onTap: (m) =>
                  context.pushDetail('/vod/detail?id=${Uri.encodeComponent(m.id)}'),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _openSimilarMovie(
    BuildContext context,
    WidgetRef ref,
    TmdbRankEntry entry,
  ) async {
    final normalized = entry.title.trim().toLowerCase();
    final subscriptionId = ref.read(activeSubscriptionProvider)?.id;
    final parental = ref.read(contentFilterProvider);
    final categories = ref.read(vodCategoryFilterProvider);
    final listener = ref.listenManual(moviesCompactProvider, (_, __) {});
    try {
      final movies = await ref.read(moviesCompactProvider.future);
      if (!context.mounted ||
          ref.read(activeSubscriptionProvider)?.id != subscriptionId ||
          !identical(ref.read(contentFilterProvider), parental) ||
          !identical(ref.read(vodCategoryFilterProvider), categories)) {
        return;
      }
      for (final movie in movies) {
        if (movie.title.trim().toLowerCase() == normalized) {
          context.pushDetail('/vod/detail?id=${Uri.encodeComponent(movie.id)}');
          return;
        }
      }
    } catch (error) {
      LoggerService.instance.error(
        'Recherche du film recommandé dans le catalogue : ${error.runtimeType}',
        tag: 'catalog',
      );
      if (context.mounted) {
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
      builder: (_) => _SimilarEntrySheet(entry: entry),
    );
  }

  Color _getSourceColor(String source) {
    switch (source.toLowerCase()) {
      case 'tmdb':
        return Colors.green;
      case 'tvmaze':
        return Colors.blue;
      case 'omdb':
        return Colors.orange;
      case 'ai':
        return Colors.purple;
      default:
        return Colors.grey;
    }
  }

  String _formatCurrency(int amount) {
    if (amount >= 1000000000) {
      return '\$${(amount / 1000000000).toStringAsFixed(1)}B';
    } else if (amount >= 1000000) {
      return '\$${(amount / 1000000).toStringAsFixed(1)}M';
    } else if (amount >= 1000) {
      return '\$${(amount / 1000).toStringAsFixed(0)}K';
    }
    return '\$$amount';
  }

  static String _companiesSummary(List<String> companies) {
    if (companies.length <= 3) return companies.join(', ');
    return '${companies.take(3).join(', ')} et ${companies.length - 3} autres';
  }

  static String _formatDuration(int ms) {
    final total = Duration(milliseconds: ms);
    final h = total.inHours;
    final m = total.inMinutes.remainder(60);
    if (h > 0) return '${h}h ${m.toString().padLeft(2, '0')}';
    return '$m min';
  }

  Future<void> _launchTrailer(BuildContext context, String url) async {
    final result = await safeAsync(
      () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
      context: '_launchTrailer',
    );
    if (result.isFailure && context.mounted) {
      LoggerService.instance
          .warning('_launchTrailer failed', error: result.errorOrNull);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(AppLocalizations.of(context).detailTrailerFailed),),
      );
    }
  }
}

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
                height: 280,
                child: DirectionalFocusBoundary(
                  lockedAxis: Axis.horizontal,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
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
        height: 280,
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
              height: 280,
              child: DirectionalFocusBoundary(
                lockedAxis: Axis.horizontal,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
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
        height: 280,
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
                      '${entry.voteCount} votes',
                      style: textTheme.bodySmall
                          ?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                ],
              ),
              if (entry.overview.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text(
                  'Synopsis',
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
