import 'package:material_ui/material_ui.dart';
import 'package:orbit_3d_flutter/core/widgets/orbit_cached_image.dart';
import 'package:orbit_3d_flutter/core/widgets/media_action_button.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:orbit_3d_flutter/features/player/player_screen.dart';
import 'package:orbit_3d_flutter/models/series.dart';
import 'package:orbit_3d_flutter/models/download.dart';
import 'package:orbit_3d_flutter/features/downloads/download_access.dart';
import 'package:orbit_3d_flutter/features/downloads/download_file.dart';
import 'package:orbit_3d_flutter/models/watched_episode.dart';
import 'package:orbit_3d_flutter/models/favorite_entry.dart';
import 'package:orbit_3d_flutter/features/favorites/widgets/favorite_toggle.dart';
import 'package:orbit_3d_flutter/features/downloads/widgets/download_button.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/providers/watched_episodes_provider.dart';
import 'package:orbit_3d_flutter/providers/advanced_settings_provider.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_focus.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';
import 'package:orbit_3d_flutter/services/playback_progress_service.dart';
import 'package:orbit_3d_flutter/services/download_snapshot.dart';

/// Page intermédiaire d'un épisode de série : infos + boutons « Démarrer »
/// et « Reprendre » (si une progression de lecture existe pour l'épisode).
class EpisodeDetailScreen extends ConsumerStatefulWidget {
  const EpisodeDetailScreen({
    super.key,
    required this.series,
    required this.episode,
    this.offlineTask,
  });

  final Series series;
  final Episode episode;
  final DownloadTask? offlineTask;

  @override
  ConsumerState<EpisodeDetailScreen> createState() =>
      _EpisodeDetailScreenState();
}

class _EpisodeDetailScreenState extends ConsumerState<EpisodeDetailScreen> {
  Series get series => widget.series;
  Episode get episode => widget.episode;
  bool get _canPlay =>
      widget.offlineTask != null || episode.streamUrl.isNotEmpty;
  final FocusNode _resumeFocus = FocusNode(debugLabel: 'Resume episode');
  bool _waitingForResumeFocus = false;
  bool _resumeFocusScheduled = false;

  @override
  void dispose() {
    _resumeFocus.dispose();
    super.dispose();
  }

  void _focusResumeIfReady() {
    if (!_waitingForResumeFocus ||
        _resumeFocusScheduled ||
        !mounted ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    final id = _progressId(ref.read(currentProfileProvider)?.id ?? '');
    if (ref.read(playbackProgressServiceProvider).get(id)?.hasProgress !=
        true) {
      return;
    }
    _resumeFocusScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _resumeFocusScheduled = false;
      if (mounted &&
          ModalRoute.of(context)?.isCurrent == true &&
          _waitingForResumeFocus &&
          _canPlay &&
          ref
                  .read(playbackProgressServiceProvider)
                  .get(
                    _progressId(ref.read(currentProfileProvider)?.id ?? ''),
                  )
                  ?.hasProgress ==
              true &&
          _resumeFocus.context != null &&
          _resumeFocus.canRequestFocus) {
        _waitingForResumeFocus = false;
        _resumeFocus.requestFocus();
      }
    });
  }

  String _progressId(String profileId) =>
      PlaybackProgressService.idForProfile(profileId, 'episode-${episode.id}');

  String _label(AppLocalizations l) {
    final number = 'S${episode.season.toString().padLeft(2, '0')}'
        'E${episode.episodeNumber.toString().padLeft(2, '0')}';
    var title = episode.title.trim();
    if (title.startsWith(series.title)) {
      title = title
          .substring(series.title.length)
          .replaceFirst(RegExp(r'^\s*[-–—]\s*'), '');
    }
    if (title.isEmpty) return '${l.episode} $number';
    return '$number — $title';
  }

  FavoriteEntry get _favoriteEntry => FavoriteEntry(
        type: ContentType.series,
        id: series.id,
        title: series.title,
        posterUrl: series.coverUrl,
        subtitle: series.genre,
        streamUrl: episode.streamUrl,
      );

  Future<void> _openPlayer(
    BuildContext context,
    WidgetRef ref, {
    required String progressId,
    int? positionMs,
  }) async {
    if (!_canPlay) return;
    if (widget.offlineTask != null &&
        (!canOpenDownloadedContent(context, widget.offlineTask!) ||
            !downloadedFileAvailable(context, widget.offlineTask!))) {
      return;
    }
    final label = _label(AppLocalizations.of(context));
    // Le statut « vu » est décidé par la progression : il n'est posé qu'à
    // 80 % regardés (voir `_saveProgress` du player). Rien à enregistrer ici.
    await context.push(
      '/player',
      extra: PlayerRouteData(
        streamUrl: widget.offlineTask?.localPath ?? episode.streamUrl,
        isLocalFile: widget.offlineTask != null,
        title: label,
        progressId: progressId,
        initialPositionMs: positionMs,
        contentType: PlaybackContentType.series,
        posterUrl: series.coverUrl,
        subtitle: series.genre,
        rating: series.rating > 0 ? series.rating : null,
        genre: series.genre.isNotEmpty ? series.genre : null,
        year: series.year,
        seriesName: series.title,
        episodeLabel: label,
        favorite: _favoriteEntry,
        series: series,
        episode: episode,
      ),
    );
    if (!mounted) return;
    _waitingForResumeFocus = true;
    _focusResumeIfReady();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(playbackProgressServiceProvider, (_, __) {
      _focusResumeIfReady();
    });
    final l = AppLocalizations.of(context);
    final label = _label(l);
    final progressId = _progressId(ref.watch(currentProfileProvider)?.id ?? '');
    final progress = ref.watch(playbackProgressServiceProvider).get(progressId);
    final hasProgress = progress?.hasProgress ?? false;
    _focusResumeIfReady();
    final scheme = Theme.of(context).colorScheme;
    final isTvLayout = MediaQuery.sizeOf(context).width >= 900;
    final profile = ref.watch(currentProfileProvider);
    final isWatched = profile != null &&
        ref.watch(watchedEpisodesProvider).containsKey(
              WatchedEpisodeEntry.keyFor(
                profileId: profile.id,
                seriesId: series.id,
                season: episode.season,
                episodeNumber: episode.episodeNumber,
                episodeId: episode.id,
              ),
            );

    return Scaffold(
      appBar: AppBar(
        leading: context.canPop()
            ? TvFocus(
                onActivate: () => context.pop(),
                child: IconButton(
                  icon: const Icon(Icons.arrow_back_rounded),
                  tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                  onPressed: () => context.pop(),
                ),
              )
            : null,
        title: Text(l.episode),
        actions: [
          FavoriteToggle(entry: _favoriteEntry),
          if (widget.offlineTask != null &&
              readDownloadSnapshot(widget.offlineTask!)
                  is DownloadEpisodeSnapshot)
            IconButton(
              tooltip: l.series,
              icon: const Icon(Icons.info_outline),
              onPressed: () {
                if (canOpenDownloadedContent(context, widget.offlineTask!)) {
                  context.push('/series/offline-detail',
                      extra: widget.offlineTask,);
                }
              },
            ),
          if (widget.offlineTask == null)
            DownloadButton(
              mediaItemId: episode.id,
              title: label,
              streamUrl: episode.streamUrl,
              posterUrl: series.coverUrl,
              contentType: 'series',
              series: series,
              episode: episode,
            ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: SizedBox(
                    width: 140,
                    height: 210,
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
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        series.title,
                        style: Theme.of(context)
                            .textTheme
                            .titleLarge
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        label,
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        [
                          if (series.year > 0) '${series.year}',
                          if (series.genre.isNotEmpty) series.genre,
                          if (series.rating > 0)
                            '★ ${series.rating.toStringAsFixed(1)}',
                        ].join('  •  '),
                        style: Theme.of(context)
                            .textTheme
                            .bodyMedium
                            ?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            FocusTraversalGroup(
              child: Wrap(
                spacing: 16,
                runSpacing: 12,
                children: [
                  MediaActionButton(
                    autofocus: !hasProgress && _canPlay,
                    onPressed: _canPlay
                        ? () => _openPlayer(
                              context,
                              ref,
                              progressId: progressId,
                            )
                        : null,
                    icon: Icons.play_arrow_rounded,
                    label: l.start,
                    isTvLayout: isTvLayout,
                  ),
                  MediaActionButton(
                    focusNode: _resumeFocus,
                    autofocus: hasProgress && _canPlay,
                    onPressed: hasProgress && _canPlay
                        ? () => _openPlayer(
                              context,
                              ref,
                              progressId: progressId,
                              positionMs: progress!.positionMs,
                            )
                        : null,
                    icon: Icons.replay_rounded,
                    label: l.resumeAction,
                    isTvLayout: isTvLayout,
                  ),
                  MediaActionButton(
                    onPressed: profile == null || isWatched
                        ? null
                        : () async {
                            try {
                              await ref
                                  .read(watchedEpisodesProvider.notifier)
                                  .record(series, episode);
                            } catch (_) {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(l.episodeMarkWatchedFailed),
                                  ),
                                );
                              }
                            }
                          },
                    icon: isWatched
                        ? Icons.check_circle
                        : Icons.check_circle_outline,
                    label: isWatched
                        ? l.episodeAlreadyWatched
                        : l.episodeMarkWatched,
                    isTvLayout: isTvLayout,
                  ),
                ],
              ),
            ),
            if (hasProgress && progress != null && progress.durationMs > 0) ...[
              const SizedBox(height: 16),
              LinearProgressIndicator(value: progress.fraction),
              const SizedBox(height: 8),
              Text(
                l.episodeResumeAt(_formatDuration(progress.positionMs)),
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
            if (series.description.isNotEmpty) ...[
              const SizedBox(height: 20),
              Text(
                AppLocalizations.of(context).browseSynopsis,
                style: Theme.of(context)
                    .textTheme
                    .titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Text(
                series.description,
                style: Theme.of(context)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(color: scheme.onSurfaceVariant, height: 1.4),
              ),
            ],
          ],
        ),
      ),
    );
  }

  static String _formatDuration(int ms) {
    final total = Duration(milliseconds: ms);
    final h = total.inHours;
    final m = total.inMinutes.remainder(60);
    if (h > 0) return '${h}h ${m.toString().padLeft(2, '0')}';
    return '$m min';
  }
}
