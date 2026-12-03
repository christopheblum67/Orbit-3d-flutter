import 'package:flutter/material.dart';
import 'package:orbit_3d_flutter/core/widgets/orbit_cached_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:orbit_3d_flutter/features/player/player_screen.dart';
import 'package:orbit_3d_flutter/models/series.dart';
import 'package:orbit_3d_flutter/models/favorite_entry.dart';
import 'package:orbit_3d_flutter/features/favorites/widgets/favorite_toggle.dart';
import 'package:orbit_3d_flutter/features/downloads/widgets/download_button.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/providers/advanced_settings_provider.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_focus.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';

/// Page intermédiaire d'un épisode de série : infos + boutons « Démarrer »
/// et « Reprendre » (si une progression de lecture existe pour l'épisode).
class EpisodeDetailScreen extends ConsumerWidget {
  const EpisodeDetailScreen({
    super.key,
    required this.series,
    required this.episode,
  });

  final Series series;
  final Episode episode;

  String get _progressId => 'episode-${episode.id}';

  String get _label {
    final number = 'S${episode.season.toString().padLeft(2, '0')}'
        'E${episode.episodeNumber.toString().padLeft(2, '0')}';
    var title = episode.title.trim();
    if (title.startsWith(series.title)) {
      title = title
          .substring(series.title.length)
          .replaceFirst(RegExp(r'^\s*[-–—]\s*'), '');
    }
    if (title.isEmpty) return 'Épisode $number';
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

  void _openPlayer(BuildContext context, WidgetRef ref, {int? positionMs}) {
    if (episode.streamUrl.isEmpty) return;
    // Le statut « vu » est décidé par la progression : il n'est posé qu'à
    // 80 % regardés (voir `_saveProgress` du player). Rien à enregistrer ici.
    context.push(
      '/player',
      extra: PlayerRouteData(
        streamUrl: episode.streamUrl,
        title: _label,
        progressId: _progressId,
        initialPositionMs: positionMs,
        contentType: PlaybackContentType.series,
        posterUrl: series.coverUrl,
        subtitle: series.genre,
        rating: series.rating > 0 ? series.rating : null,
        genre: series.genre.isNotEmpty ? series.genre : null,
        year: series.year,
        seriesName: series.title,
        episodeLabel: _label,
        favorite: _favoriteEntry,
        series: series,
        episode: episode,
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final progress = ref.watch(playbackProgressProvider(_progressId));
    final hasProgress = progress?.hasProgress ?? false;
    final canResume = hasProgress && episode.streamUrl.isNotEmpty;
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        leading: context.canPop()
            ? TvFocus(
                onActivate: () => context.pop(),
                child: IconButton(
                  icon: const Icon(Icons.arrow_back_rounded),
                  tooltip: 'Retour',
                  onPressed: () => context.pop(),
                ),
              )
            : null,
        title: Text(l.episode),
        actions: [
          FavoriteToggle(entry: _favoriteEntry),
          DownloadButton(
            mediaItemId: episode.id,
            title: _label,
            streamUrl: episode.streamUrl,
            posterUrl: series.coverUrl,
            contentType: 'series',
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
                        _label,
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
            // Boutons Lecture / Reprendre : navigation D-pad TV avec
            // autofocus sur l'action principale (Lecture).
            FocusTraversalGroup(
              key: ValueKey('episode-play-buttons-$canResume'),
              policy: OrderedTraversalPolicy(),
              child: Row(
                children: [
                  Expanded(
                    child: TvFocus(
                      autofocus: !canResume,
                      onActivate: () => _openPlayer(context, ref),
                      child: FilledButton.icon(
                        onPressed: () => _openPlayer(context, ref),
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: Text(l.start),
                        style: FilledButton.styleFrom(
                          padding:
                              const EdgeInsets.symmetric(vertical: 14),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TvFocus(
                      autofocus: canResume,
                      onActivate: hasProgress && episode.streamUrl.isNotEmpty
                          ? () => _openPlayer(
                                context,
                                ref,
                                positionMs: progress!.positionMs,
                              )
                          : null,
                      child: OutlinedButton.icon(
                        onPressed: hasProgress && episode.streamUrl.isNotEmpty
                            ? () => _openPlayer(
                                  context,
                                  ref,
                                  positionMs: progress!.positionMs,
                                )
                            : null,
                        icon: const Icon(Icons.replay_rounded),
                        label: const Text('Reprendre'),
                        style: OutlinedButton.styleFrom(
                          padding:
                              const EdgeInsets.symmetric(vertical: 14),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (hasProgress && progress != null && progress.durationMs > 0) ...[
              const SizedBox(height: 16),
              LinearProgressIndicator(value: progress.fraction),
              const SizedBox(height: 8),
              Text(
                'Repris à ${_formatDuration(progress.positionMs)}',
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
            if (series.description.isNotEmpty) ...[
              const SizedBox(height: 20),
              Text(
                'Synopsis',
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
