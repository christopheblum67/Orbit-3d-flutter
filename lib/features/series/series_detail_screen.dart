import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:orbit_3d_flutter/core/navigation/detail_stack_guard.dart';
import 'package:orbit_3d_flutter/core/widgets/edge_locked_focus_group.dart';
import 'package:orbit_3d_flutter/core/widgets/directional_focus_boundary.dart';
import 'package:orbit_3d_flutter/core/widgets/orbit_cached_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:orbit_3d_flutter/models/series.dart';
import 'package:orbit_3d_flutter/models/series_detail.dart';
import 'package:orbit_3d_flutter/models/favorite_entry.dart';
import 'package:orbit_3d_flutter/models/watched_episode.dart';
import 'package:orbit_3d_flutter/features/favorites/widgets/favorite_toggle.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/providers/advanced_settings_provider.dart';
import 'package:orbit_3d_flutter/providers/tv_mode_provider.dart';
import 'package:orbit_3d_flutter/services/playback_progress_service.dart';
import 'package:orbit_3d_flutter/providers/watched_episodes_provider.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_focus.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_scroll_to_top.dart';
import 'package:orbit_3d_flutter/core/widgets/widgets.dart';
import 'package:orbit_3d_flutter/core/widgets/cast_carousel.dart';
import 'package:orbit_3d_flutter/services/user_friendly_error.dart';
import 'package:orbit_3d_flutter/core/utils/safe_async.dart';
import 'package:orbit_3d_flutter/services/player_track_prefs.dart';
import 'package:orbit_3d_flutter/services/stream_audio_tracks.dart';
import 'package:orbit_3d_flutter/services/stream_subtitle_tracks.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';
import 'package:orbit_3d_flutter/features/widgets/translated_synopsis_view.dart';
import 'package:orbit_3d_flutter/features/downloads/download_access.dart';
import 'package:orbit_3d_flutter/models/download.dart';
import 'package:orbit_3d_flutter/providers/vod_category_filter_provider.dart';
import 'package:orbit_3d_flutter/services/download_snapshot.dart';

part 'series_detail_header.dart';
part 'series_detail_episodes.dart';
part 'series_detail_tracks.dart';

class OfflineSeriesDetailScreen extends ConsumerWidget {
  const OfflineSeriesDetailScreen({super.key, required this.task});

  final DownloadTask task;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final filter = ref.watch(contentFilterProvider);
    final categories = ref.watch(vodCategoryFilterProvider);
    final activeId = ref.watch(activeSubscriptionProvider)?.id;
    final visible =
        (task.subscriptionId == null || task.subscriptionId == activeId) &&
            isDownloadVisible(
              task,
              filter,
              categories,
            );
    final downloadedTasks = ref.watch(downloadTasksStreamProvider).value;
    final snapshot = readDownloadSnapshot(task);
    if (!visible || snapshot is! DownloadEpisodeSnapshot) {
      return Scaffold(
        appBar: AppBar(title: Text(l.series)),
        body: Center(child: Text(l.detailUnavailable)),
      );
    }
    final series = snapshot.series;
    final detail = snapshot.detail ?? SeriesDetail.fromSeries(series);
    final episodes = <(DownloadEpisodeSnapshot, DownloadTask)>[];
    final tasks = <DownloadTask>[...?downloadedTasks, task];
    final seen = <String>{};
    for (final item in tasks) {
      if (!seen.add(item.id) ||
          !item.isCompleted ||
          item.seriesId != series.id ||
          item.subscriptionId != task.subscriptionId ||
          !isDownloadVisible(item, filter, categories)) {
        continue;
      }
      final saved = readDownloadSnapshot(item);
      if (saved is DownloadEpisodeSnapshot) episodes.add((saved, item));
    }
    episodes.sort((a, b) {
      final bySeason = a.$1.episode.season.compareTo(b.$1.episode.season);
      return bySeason != 0
          ? bySeason
          : a.$1.episode.episodeNumber.compareTo(b.$1.episode.episodeNumber);
    });
    return Scaffold(
      appBar: AppBar(),
      body: ListView(
        children: [
          _SeriesHeader(
            series: detail,
            baseSeries: series,
            l: l,
            offline: true,
          ),
          for (final (saved, item) in episodes)
            Builder(
              builder: (context) {
                final episode = saved.episode;
                final number = 'S${episode.season.toString().padLeft(2, '0')}'
                    'E${episode.episodeNumber.toString().padLeft(2, '0')}';
                void open() {
                  if (canOpenDownloadedContent(context, item)) {
                    context.push('/episode/detail', extra: (saved, item));
                  }
                }

                return TvFocus(
                  onActivate: open,
                  child: ListTile(
                    leading: const Icon(Icons.download_done),
                    title: Text('$number — ${episode.title}'),
                    onTap: open,
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

class SeriesDetailScreen extends ConsumerWidget {
  const SeriesDetailScreen({
    super.key,
    required this.seriesId,
    this.title = '',
  });

  final String seriesId;
  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    // Garde-fou : si l'identifiant est vide (navigation via `extra` au lieu
    // de query parameters), on affiche un message clair au lieu de laisser
    // l'API planter sur un ID vide.
    if (seriesId.isEmpty) {
      return Scaffold(
        appBar: AppBar(
          leading: context.canPop()
              ? TvFocus(
                  onActivate: () => context.pop(),
                  child: IconButton(
                    icon: const Icon(Icons.arrow_back_rounded),
                    tooltip: l.profileBack,
                    onPressed: () => context.pop(),
                  ),
                )
              : null,
          title: Text(l.detailUnavailable),
        ),
        body: ErrorState(
          icon: Icons.tv,
          title: l.detailUnavailable,
          message: l.seriesMissingId,
          onRetry: () => context.pop(),
        ),
      );
    }

    // D'abord charger la série de base depuis Xtream
    final baseSeriesAsync = ref.watch(seriesInfoProvider(seriesId));

    return baseSeriesAsync.when(
      data: (baseSeries) {
        // Puis enrichir avec les métadonnées externes
        final detailAsync = ref.watch(seriesDetailProvider(baseSeries));

        return Scaffold(
          appBar: AppBar(
            leading: context.canPop()
                ? TvFocus(
                    onActivate: () => context.pop(),
                    child: IconButton(
                      icon: const Icon(Icons.arrow_back_rounded),
                      tooltip: l.profileBack,
                      onPressed: () => context.pop(),
                    ),
                  )
                : null,
            // Le titre est déjà affiché dans l'en-tête de la fiche.
            actions: [
              FavoriteToggle(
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
              ),
            ],
          ),
          body: detailAsync.when(
            data: (detail) => TvScrollToTop(
              child: _SeriesDetailContent(
                detail: detail,
                baseSeries: baseSeries,
              ),
            ),
            loading: () => LoadingState(message: l.seriesEnriching),
            error: (err, _) => ErrorState(
              icon: Icons.tv,
              title: l.detailUnavailable,
              message: userFriendlyError(err),
              onRetry: () => ref.invalidate(seriesDetailProvider(baseSeries)),
            ),
          ),
        );
      },
      loading: () => LoadingState(message: l.seriesLoading),
      error: (err, _) => ErrorState(
        icon: Icons.tv,
        title: l.seriesNotFound,
        message: userFriendlyError(err),
        onRetry: () => ref.invalidate(seriesInfoProvider(seriesId)),
      ),
    );
  }
}

class _SeriesDetailContent extends ConsumerStatefulWidget {
  const _SeriesDetailContent({
    required this.detail,
    required this.baseSeries,
  });

  final SeriesDetail detail;
  final Series baseSeries;

  @override
  ConsumerState<_SeriesDetailContent> createState() =>
      _SeriesDetailContentState();
}

class _SeriesDetailContentState extends ConsumerState<_SeriesDetailContent> {
  int? _selectedSeason;

  SeriesDetail get detail => widget.detail;
  Series get baseSeries => widget.baseSeries;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final episodesBySeason = <int, List<Episode>>{};
    final orderedEpisodes = baseSeries.episodes.asMap().entries.toList()
      ..sort((a, b) {
        final seasonOrder = a.value.season.compareTo(b.value.season);
        if (seasonOrder != 0) return seasonOrder;
        final episodeOrder =
            a.value.episodeNumber.compareTo(b.value.episodeNumber);
        return episodeOrder != 0 ? episodeOrder : a.key.compareTo(b.key);
      });
    final episodes = orderedEpisodes.map((entry) => entry.value).toList();
    for (final episode in episodes) {
      episodesBySeason.putIfAbsent(episode.season, () => []).add(episode);
    }
    final seasons = episodesBySeason.keys.toList()..sort();
    final seenBySeason = <int, int>{
      if (seasons.length > 1)
        for (final season in seasons)
          season: _seenCountFor(ref, episodesBySeason[season]!),
    };

    final header = SliverToBoxAdapter(
      child: _SeriesHeader(series: detail, baseSeries: baseSeries, l: l),
    );

    // Section « Reprendre » : épisodes avec une progression en cours
    // (0 < % regardé < 80 %), affichée au-dessus des saisons.
    final resumeEpisodes = _resumeEpisodesFor(ref);
    final focusEpisode = _episodeToFocus(ref, episodes);
    final season = seasons.contains(_selectedSeason)
        ? _selectedSeason
        : focusEpisode?.season ?? seasons.lastOrNull;
    final guests =
        season == null ? null : detail.getGuestStarsForSeason(season);
    final theme = Theme.of(context);
    final seasonFontSize = (theme.tabBarTheme.labelStyle?.fontSize ??
            theme.textTheme.titleSmall?.fontSize ??
            14) *
        1.4;
    final seasonTabHeight = math.max(
      46.0 * 1.4,
      MediaQuery.textScalerOf(context).scale(seasonFontSize) * 1.3 + 16,
    );
    final seasonLabelStyle = TextStyle(
      fontSize: seasonFontSize,
      fontWeight: FontWeight.w700,
    );
    Tab seasonTab(int number) {
      final episodes = episodesBySeason[number]!;
      final seen = seenBySeason[number]!;
      final complete = episodes.isNotEmpty && seen == episodes.length;
      final label = l.seasonNumber(number);
      return Tab(
        height: seasonTabHeight,
        child: Semantics(
          label: complete
              ? '$label, ${l.episodesWatchedCount(seen, episodes.length)}'
              : label,
          child: ExcludeSemantics(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(label),
                if (complete) ...[
                  const SizedBox(width: 6),
                  Icon(
                    Icons.check_circle,
                    key: ValueKey('season-complete-$number'),
                    color: _watchedGreen,
                    size: seasonFontSize,
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }

    final scrollView = CustomScrollView(
      cacheExtent: 1500,
      slivers: [
        header,
        if (resumeEpisodes.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SectionHeader(
                  icon: Icons.replay_rounded,
                  title: l.resumeAction,
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    l.episodesInProgress(resumeEpisodes.length),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                _episodeActionsHint(context),
              ],
            ),
          ),
          _episodeCarousel(resumeEpisodes, resume: true),
        ],
        if (season == null)
          SliverToBoxAdapter(
            child: EmptyState(
              icon: Icons.video_library_outlined,
              title: l.noEpisodes,
              message: l.seriesNoEpisodesHint,
            ),
          )
        else ...[
          if (seasons.length > 1)
            SliverToBoxAdapter(
              child: Material(
                color: scheme.surface,
                child: EdgeLockedFocusGroup(
                  axis: Axis.horizontal,
                  child: TabBar(
                    isScrollable: true,
                    tabAlignment: TabAlignment.start,
                    labelStyle: seasonLabelStyle,
                    unselectedLabelStyle: seasonLabelStyle,
                    labelPadding:
                        const EdgeInsets.symmetric(horizontal: 16 * 1.4),
                    onTap: (index) =>
                        setState(() => _selectedSeason = seasons[index]),
                    tabs: [
                      for (final number in seasons) seasonTab(number),
                    ],
                  ),
                ),
              ),
            ),
          ..._seasonSlivers(
            context,
            ref: ref,
            season: season,
            episodes: episodesBySeason[season]!,
            total: episodesBySeason[season]!.length,
            compact: seasons.length > 1,
            initialFocusEpisodeId:
                _selectedSeason == null && focusEpisode?.season == season
                    ? focusEpisode?.id
                    : null,
            l: l,
          ),
        ],
        SliverToBoxAdapter(
          child: _SeriesTrackPreferences(seriesId: baseSeries.id),
        ),
        if (guests != null && guests.isNotEmpty)
          SliverToBoxAdapter(
            child: CastCarousel(
              actors: guests,
              title: l.specialGuestsSeason(season!),
              maxVisible: 10,
              showCharacter: true,
              itemWidth: 120,
              imageSize: 80,
              onActorTap: (actor) =>
                  context.pushDetail('/actor/detail', extra: actor),
            ),
          ),
      ],
    );
    if (seasons.length < 2) return scrollView;
    return DefaultTabController(
      key: ValueKey(seasons.join(',')),
      length: seasons.length,
      initialIndex: seasons.indexOf(season!),
      child: scrollView,
    );
  }

  /// Épisodes « à reprendre » : une progression de lecture existe et est
  /// inférieure au seuil de 80 % (au-delà, l'épisode est considéré « vu »).
  List<Episode> _resumeEpisodesFor(WidgetRef ref) {
    final result = <Episode>[];
    final progressService = ref.watch(playbackProgressServiceProvider);
    final profileId = ref.watch(currentProfileProvider)?.id ?? '';
    for (final episode in baseSeries.episodes) {
      final progress = progressService.get(
        PlaybackProgressService.idForProfile(
          profileId,
          'episode-${episode.id}',
        ),
      );
      if (progress != null &&
          progress.hasProgress &&
          progress.fraction > 0 &&
          progress.fraction < _autoWatchedThreshold) {
        result.add(episode);
      }
    }
    return result;
  }

  Episode? _episodeToFocus(WidgetRef ref, List<Episode> episodes) {
    if (episodes.isEmpty) return null;

    Episode latestSeasonStart() => episodes.first;

    final profileId = ref.watch(currentProfileProvider)?.id ?? '';
    if (profileId.isEmpty) return latestSeasonStart();

    final progressService = ref.watch(playbackProgressServiceProvider);
    final watchedEpisodes = ref.watch(watchedEpisodesProvider);
    final completed = <bool>[];
    final inProgress = <bool>[];
    for (final episode in episodes) {
      final watched = watchedEpisodes.containsKey(
        WatchedEpisodeEntry.keyFor(
          profileId: profileId,
          seriesId: baseSeries.id,
          season: episode.season,
          episodeNumber: episode.episodeNumber,
          episodeId: episode.id,
        ),
      );
      final progress = progressService.get(
        PlaybackProgressService.idForProfile(
          profileId,
          'episode-${episode.id}',
        ),
      );
      final isCompleted = watched ||
          (progress != null && progress.fraction >= _autoWatchedThreshold);
      completed.add(isCompleted);
      inProgress.add(
        !isCompleted &&
            progress != null &&
            progress.hasProgress &&
            progress.fraction > 0,
      );
    }

    for (var index = episodes.length - 1; index >= 0; index--) {
      if (inProgress[index]) return episodes[index];
    }

    for (var index = episodes.length - 1; index >= 0; index--) {
      if (!completed[index]) continue;
      return index + 1 < episodes.length
          ? episodes[index + 1]
          : episodes[index];
    }

    return latestSeasonStart();
  }

  int _seenCountFor(WidgetRef ref, List<Episode> episodes) {
    final profile = ref.watch(currentProfileProvider);
    if (episodes.isEmpty) return 0;
    final progressService = ref.watch(playbackProgressServiceProvider);
    final watchedEpisodes = ref.watch(watchedEpisodesProvider);
    var seen = 0;
    for (final episode in episodes) {
      final isVu = watchedEpisodes.containsKey(
        WatchedEpisodeEntry.keyFor(
          profileId: profile?.id ?? '',
          seriesId: baseSeries.id,
          season: episode.season,
          episodeNumber: episode.episodeNumber,
          episodeId: episode.id,
        ),
      );
      if (isVu) {
        seen++;
        continue;
      }
      final progress = progressService.get(
        PlaybackProgressService.idForProfile(
          profile?.id ?? '',
          'episode-${episode.id}',
        ),
      );
      if (progress != null && progress.fraction >= _autoWatchedThreshold) {
        seen++;
      }
    }
    return seen;
  }

  /// Slivers d'une saison :
  ///  - `compact` (mode onglets) : simple rappel « X/Y vus », pas de gros
  ///    titre de section redondant avec l'onglet ;
  ///  - sinon : en-tête de section classique « Saison N ».
  List<Widget> _seasonSlivers(
    BuildContext context, {
    required WidgetRef ref,
    required int season,
    required List<Episode> episodes,
    required int total,
    required bool compact,
    String? initialFocusEpisodeId,
    required AppLocalizations l,
  }) {
    final seen = _seenCountFor(ref, episodes);
    return [
      if (compact)
        seen > 0
            ? SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                  child: Text(
                    l.episodesWatchedCount(seen, total),
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: _watchedGreen),
                  ),
                ),
              )
            : const SliverToBoxAdapter(child: SizedBox.shrink())
      else
        SliverToBoxAdapter(
          child: SectionHeader(
            icon: Icons.play_circle_outline,
            title: l.seasonNumber(season),
            subtitle: _seasonSubtitle(total: total, seen: seen),
          ),
        ),
      SliverToBoxAdapter(child: _episodeActionsHint(context)),
      _episodeCarousel(
        episodes,
        season: season,
        initialFocusEpisodeId: initialFocusEpisodeId,
      ),
    ];
  }

  Widget _episodeActionsHint(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
        child: Text(
          AppLocalizations.of(context).episodeActionsHelp,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
        ),
      );

  Widget _episodeCarousel(
    List<Episode> episodes, {
    bool resume = false,
    int? season,
    String? initialFocusEpisodeId,
  }) {
    return SliverToBoxAdapter(
      child: _EpisodeCarousel(
        key: ValueKey(resume ? 'resume-carousel' : 'season-carousel-$season'),
        series: baseSeries,
        episodes: episodes,
        resume: resume,
        initialFocusEpisodeId: initialFocusEpisodeId,
      ),
    );
  }

  String _seasonSubtitle({required int total, required int seen}) {
    final l = AppLocalizations.of(context);
    if (seen == 0) return l.episodesCount(total);
    return l.episodesWatchedCount(seen, total);
  }
}
