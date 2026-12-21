import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:orbit_3d_flutter/providers/tv_mode_provider.dart';
import 'package:go_router/go_router.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/providers/favorites_provider.dart';
import 'package:orbit_3d_flutter/providers/recently_watched_provider.dart';
import 'package:orbit_3d_flutter/models/channel.dart';
import 'package:orbit_3d_flutter/models/category.dart';
import 'package:orbit_3d_flutter/models/epg_program.dart';
import 'package:orbit_3d_flutter/models/favorite_entry.dart';
import 'package:orbit_3d_flutter/models/subscription.dart';
import 'package:orbit_3d_flutter/core/widgets/error_state.dart';
import 'package:orbit_3d_flutter/core/widgets/loading_state.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_focus.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_safe_area.dart';
import 'package:orbit_3d_flutter/core/utils/epg_lookup.dart';
import 'package:orbit_3d_flutter/features/epg/replay_utils.dart';
import 'package:orbit_3d_flutter/core/utils/logger_service.dart';
import 'package:orbit_3d_flutter/core/utils/safe_async.dart';
import 'package:orbit_3d_flutter/utils/epg_search.dart';
import 'package:orbit_3d_flutter/utils/epg_gap_filler.dart';
import 'package:orbit_3d_flutter/core/utils/epg_day_window.dart';
import 'package:orbit_3d_flutter/features/epg/widgets/epg_grid_2d_view.dart';
import 'package:orbit_3d_flutter/features/epg/widgets/epg_headbar.dart';
import 'package:orbit_3d_flutter/features/epg/widgets/epg_timeline_controller.dart';
import 'package:orbit_3d_flutter/features/epg/widgets/catch_up_screen.dart';
import 'package:orbit_3d_flutter/features/epg/widgets/epg_preview_header.dart';
import 'package:orbit_3d_flutter/features/epg/epg_player_launcher.dart';
import 'package:orbit_3d_flutter/features/player/player_route_data.dart';
import 'package:orbit_3d_flutter/providers/advanced_settings_provider.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';
part 'epg_screen_bars.dart';
part 'epg_screen_grid_wrapper.dart';
part 'epg_screen_category_bar.dart';

/// Le guide a besoin de toute la dalle (grille + 4 barres d'information) : on
/// n'y garde qu'une marge d'overscan réduite, sans retrait sous la barre
/// d'application, au lieu des 48/27 dp standard (96 px par côté en 1080p).
const EdgeInsets _epgOverscanInsets = EdgeInsets.fromLTRB(16, 0, 16, 8);

/// Barre d'application compacte (56 dp par défaut) : le titre tient sur une
/// ligne et le bouton d'actualisation garde une cible tactile de 48 dp.
const double _epgToolbarHeight = 48;

/// Guide TV (EPG) : affiche la Grille EPG seule.
///
/// Les vues lourdes (Orbite 3D) et annexes (Favoris, Recherche) ont été
/// retirées de cet écran pour éliminer la latence : l'Orbite 3D (canvas,
/// rotation, focus) était une cause probable de freeze/ANR sur les box TV.
/// Elles seront repositionnées dans d'autres sections dédiées.
class EpgScreen extends ConsumerStatefulWidget {
  const EpgScreen({super.key});

  @override
  ConsumerState<EpgScreen> createState() => _EpgScreenState();
}

class _EpgLoadingBanner extends StatelessWidget {
  const _EpgLoadingBanner();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    return Container(
      width: double.infinity,
      color: isDark ? const Color(0xFF1F2430) : scheme.surfaceContainerHigh,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              AppLocalizations.of(context).epgLoadingBanner,
              style: TextStyle(
                color: isDark ? Colors.white70 : scheme.onSurfaceVariant,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EpgScreenState extends ConsumerState<EpgScreen> {
  String? _gridCategory;
  EPGProgram? _selectedProgram;
  Channel? _selectedChannel;
  late final EpgTimelineController _timelineController;
  final Set<String> _loadingChannels = {};
  GlobalKey<_EpgGrid2DWrapperState> _gridKey = GlobalKey();
  String? _gridKeyCategory;
  bool _refreshing = false;

  /// Instant du dernier chargement réussi, remonté par la grille et affiché
  /// dans le titre de l'AppBar.
  final ValueNotifier<DateTime?> _loadedAt = ValueNotifier<DateTime?>(null);

  @override
  void initState() {
    super.initState();
// Fenêtre de la journée, partagée avec le Replay : une seule définition de
    // « la journée » dans toute l'application.
    final gridStartTime = EpgDayWindow.ofNow().start;
    _timelineController = EpgTimelineController(
      gridStartTime: gridStartTime,
      pixelsPerMinute: EpgTimelineController.defaultPixelsPerMinute,
    );
  }

  @override
  void dispose() {
    _timelineController.dispose();
    _loadedAt.dispose();
    super.dispose();
  }

  Future<void> _refreshAll() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    try {
      final initialLoad = _gridKey.currentState?._initialLoad;
      if (initialLoad != null) await safeAsync(() => initialLoad);
      if (!mounted) return;

      final api = ref.read(apiServiceProvider);
      final cache = ref.read(epgDataCacheProvider);
      final epgResult = await safeAsync(() => cache.forceRefresh(api));
      if (!mounted) return;
      if (epgResult.isSuccess) {
        ref.read(shortEpgCacheProvider).clear();
        ref.invalidate(channelEpgWindowProvider);
        ref.invalidate(channelEpgProvider);
      }

      final channelsResult = await safeAsync(() async {
        if (ref.read(activeSubscriptionProvider)?.type ==
            SubscriptionType.m3u) {
          ref.invalidate(m3uPlaylistProvider);
          ref.invalidate(liveCategoriesFromM3UProvider);
        }
        ref.invalidate(liveChannelsAllProvider);
        ref.invalidate(liveChannelsProvider);
        await ref.read(liveChannelsProvider.future);
      });
      if (!mounted) return;

      // Rechargement EN PLACE : recréer la grille (nouvelle clé) renvoyait le
      // défilement à zéro et faisait perdre le focus à la télécommande.
      await _gridKey.currentState?.reload();
      if (!mounted) return;
      if (!epgResult.isSuccess || !channelsResult.isSuccess) {
        final l = AppLocalizations.of(context);
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(
            content: Text(
              !channelsResult.isSuccess
                  ? l.epgChannelsLoadFailed
                  : l.errorLoading(l.epgGuideTv),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: _epgToolbarHeight,
        leading: context.canPop()
            ? IconButton(
                icon: const Icon(Icons.arrow_back_rounded),
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                onPressed: () => context.pop(),
              )
            : null,
        title: _EpgAppBarTitle(loadedAt: _loadedAt, refreshing: _refreshing),
        actions: [
          IconButton(
            icon: _refreshing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh_rounded),
            tooltip: l.refreshAction,
            onPressed: _refreshing ? null : _refreshAll,
          ),
        ],
      ),
      body: TvSafeArea(
        minimum: _epgOverscanInsets,
        child: _buildGrid2DTab(),
      ),
    );
  }

  Widget _buildGrid2DTab() {
    final l = AppLocalizations.of(context);
    final channelsAsync = ref.watch(liveChannelsProvider);
    final favoriteEntries = ref.watch(favoritesProvider);
    final recentEntries = ref.watch(recentlyWatchedProvider);

    return channelsAsync.when(
      data: (channels) {
        if (channels.isEmpty) {
          return Center(child: Text(l.noChannelsAvailable));
        }
        const ungroupedLabel = '__epg_ungrouped__';
        String categoryOf(Channel c) =>
            c.groupLabel.isEmpty ? ungroupedLabel : c.groupLabel;
        final groupCounts = <String, int>{};
        for (final c in channels) {
          final key = categoryOf(c);
          groupCounts[key] = (groupCounts[key] ?? 0) + 1;
        }
        final categories = [
          for (final entry in groupCounts.entries)
            MediaCategory(
              id: entry.key,
              name:
                  entry.key == ungroupedLabel ? l.catalogUngrouped : entry.key,
              count: entry.value,
            ),
        ];
        final selected = _gridCategory;
        final effective = selected == 'fav' ||
                selected == 'recent' ||
                categories.any((category) => category.id == selected)
            ? selected!
            : categories.first.id;
        if (_gridKeyCategory != effective) {
          _gridKeyCategory = effective;
          _gridKey = GlobalKey();
        }
        final favIds = favoriteEntries.values
            .where((e) => e.type == ContentType.live)
            .map((e) => e.id)
            .toSet();
        final recentIds = recentEntries.values
            .where((e) => e.type == ContentType.live)
            .map((e) => e.id)
            .toSet();
        final favCount = channels.where((c) => favIds.contains(c.id)).length;
        final recentCount =
            channels.where((c) => recentIds.contains(c.id)).length;
        final List<Channel> visible;
        if (effective == 'fav') {
          visible = channels.where((c) => favIds.contains(c.id)).toList();
        } else if (effective == 'recent') {
          visible = channels.where((c) => recentIds.contains(c.id)).toList();
        } else {
          visible = channels.where((c) => categoryOf(c) == effective).toList();
        }
        return Column(
          children: [
            // Barre d'en-tête unifiée : programme en cours + programme suivant
            // + actions (favori, lecture, info) pour la chaîne ciblée.
            _EpgHeadbarSection(
              channels: channels,
              controller: _timelineController,
            ),
            _CategoryFilterBar(
              categories: categories,
              selected: effective,
              favCount: favCount,
              recentCount: recentCount,
              onSelected: (category) =>
                  setState(() => _gridCategory = category),
            ),
            // Aperçu du programme sélectionné
            if (_selectedProgram != null)
              EPGPreviewHeader(
                channel: _selectedChannel,
                program: _selectedProgram,
                currentTimeSec: DateTime.now().millisecondsSinceEpoch ~/ 1000,
              ),
            ValueListenableBuilder<bool>(
              valueListenable: ref.read(epgDataCacheProvider).loading,
              builder: (context, loading, _) =>
                  loading ? const _EpgLoadingBanner() : const SizedBox.shrink(),
            ),
            Expanded(
              child: visible.isEmpty
                  ? Center(
                      child: Text(
                        effective == 'fav'
                            ? l.noFavoriteChannels
                            : effective == 'recent'
                                ? l.liveNoRecentChannel
                                : l.epgNoChannelsInCategory,
                        style: TextStyle(
                          color: Theme.of(context).brightness == Brightness.dark
                              ? Colors.white54
                              : Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  : _EpgGrid2DWrapper(
                      key: _gridKey,
                      channels: visible.map((c) => c.name).toList(),
                      channelObjects: visible,
                      timelineController: _timelineController,
                      loadingChannels: _loadingChannels,
                      onLoaded: (at) => _loadedAt.value = at,
                      onRefresh: _refreshAll,
                      onProgramSelected: (program, channel) {
                        setState(() {
                          _selectedProgram = program;
                          _selectedChannel = channel;
                        });
                        _showProgramDetails(context, program, channel, visible);
                      },
                    ),
            ),
          ],
        );
      },
      loading: () => LoadingState(message: l.epgLoadingChannels),
      error: (err, _) => ErrorState(
        icon: Icons.tv_off_rounded,
        title: l.channelsUnavailable,
        message: l.epgChannelsLoadFailed,
        onRetry: () => ref.invalidate(liveChannelsAllProvider),
      ),
    );
  }

  void _showProgramDetails(
    BuildContext context,
    EPGProgram program,
    Channel channel,
    List<Channel> channels,
  ) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final replayable = isReplayableProgram(
      program,
      now: DateTime.now(),
      channelSupportsReplay: channel.supportsReplay,
    );
    showModalBottomSheet(
      context: context,
      backgroundColor: isDark ? const Color(0xFF16181E) : scheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              program.title,
              style: TextStyle(
                color: isDark ? Colors.white : scheme.onSurface,
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              '${_formatTime(program.start)} - ${_formatTime(program.end)}',
              style: TextStyle(
                color: isDark ? Colors.white70 : scheme.onSurfaceVariant,
                fontSize: 14,
              ),
            ),
            if (channel.supportsReplay) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  Icon(
                    Icons.history,
                    color: isDark
                        ? const Color(0xFF6EE7B7)
                        : const Color(0xFF006C4C),
                    size: 14,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    l.epgReplayAvailableOnChannel,
                    style: TextStyle(
                      color: isDark
                          ? const Color(0xFF6EE7B7)
                          : const Color(0xFF006C4C),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ],
            if (program.description.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text(
                program.description,
                style: TextStyle(
                  color: isDark ? Colors.white70 : scheme.onSurfaceVariant,
                  fontSize: 14,
                ),
              ),
            ],
            const SizedBox(height: 24),
            FocusTraversalGroup(
              policy: OrderedTraversalPolicy(),
              child: Row(
                children: [
                  Expanded(
                    child: TvFocus(
                      autofocus: true,
                      onActivate: () {
                        Navigator.pop(sheetContext);
                        openEpgPlayer(context, PlayerRouteData(
                            streamUrl: channel.streamUrl,
                            title: channel.name,
                            channels: channels,
                            index: channels.indexOf(channel),
                            contentType: PlaybackContentType.live,
                          ),
                        );
                      },
                      child: FilledButton.icon(
                        icon: const Icon(Icons.play_arrow),
                        label: Text(l.watchLive),
                        onPressed: () {
                          Navigator.pop(sheetContext);
                          openEpgPlayer(context, PlayerRouteData(
                              streamUrl: channel.streamUrl,
                              title: channel.name,
                              channels: channels,
                              index: channels.indexOf(channel),
                              contentType: PlaybackContentType.live,
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  if (replayable) ...[
                    const SizedBox(width: 12),
                    Expanded(
                      child: TvFocus(
                        onActivate: () {
                          Navigator.pop(sheetContext);
                          _playReplay(context, program, channel);
                        },
                        child: FilledButton.tonalIcon(
                          icon: const Icon(Icons.replay),
                          label: Text(l.epgStartReplay),
                          onPressed: () {
                            Navigator.pop(sheetContext);
                            _playReplay(context, program, channel);
                          },
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (channel.supportsReplay) ...[
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: () {
                  Navigator.pop(sheetContext);
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => CatchUpScreen(channel: channel),
                    ),
                  );
                },
                icon: const Icon(Icons.history),
                label: Text(l.epgReplayPrograms),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Lance la lecture du replay (timeshift Xtream) d'un programme terminé.
  void _playReplay(
    BuildContext context,
    EPGProgram program,
    Channel channel,
  ) async {
    final l = AppLocalizations.of(context);
    final sub = ref.read(activeSubscriptionProvider);
    if (!context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    if (sub == null ||
        sub.type != SubscriptionType.xtream ||
        sub.baseUrl == null ||
        sub.username == null ||
        sub.password == null) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(l.replayUnsupportedM3u),
          duration: const Duration(seconds: 3),
        ),
      );
      return;
    }
    // Même constructeur unique que le Replay et le rattrapage : le
    // `catchup-source` du panel prime, et la convention `/timeshift/...` sert
    // de repli. Cette copie locale produisait un format différent, qui ne
    // fonctionne pas sur ce panel.
    final url = ref.read(apiServiceProvider).replayStreamUrl(
          channel: channel,
          baseUrl: sub.baseUrl!,
          username: sub.username!,
          password: sub.password!,
          startEpoch: program.start.millisecondsSinceEpoch ~/ 1000,
          endEpoch: program.end.millisecondsSinceEpoch ~/ 1000,
        );
    if (url.isEmpty) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(l.unableToBuildReplayUrl),
          duration: const Duration(seconds: 3),
        ),
      );
      return;
    }
    openEpgPlayer(context, PlayerRouteData(
        streamUrl: url,
        title: '${program.title} (${l.replay})',
        contentType: PlaybackContentType.replay,
      ),
    );
  }

  String _formatTime(DateTime dt) => '${dt.hour.toString().padLeft(2, '0')}:'
      '${dt.minute.toString().padLeft(2, '0')}';
}
