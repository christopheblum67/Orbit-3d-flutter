import 'dart:async';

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

      final currentLoad = _gridKey.currentState?._initialLoad;
      if (currentLoad != null) await safeAsync(() => currentLoad);
      if (!mounted) return;
      setState(() => _gridKey = GlobalKey());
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
        leading: context.canPop()
            ? IconButton(
                icon: const Icon(Icons.arrow_back_rounded),
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                onPressed: () => context.pop(),
              )
            : null,
        title: Text(l.epgGuideTv),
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
      body: TvSafeArea(child: _buildGrid2DTab()),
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
                      refreshing: _refreshing,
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
        const SnackBar(
          content: Text(
            'Replay indisponible : non pris en charge par cet abonnement (M3U).',
          ),
          duration: Duration(seconds: 3),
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
        title: '${program.title} (replay)',
        contentType: PlaybackContentType.replay,
      ),
    );
  }

  String _formatTime(DateTime dt) => '${dt.hour.toString().padLeft(2, '0')}:'
      '${dt.minute.toString().padLeft(2, '0')}';
}

/// Barre de filtrage par catégorie (groupes de chaînes) au-dessus de la grille.
class _CategoryFilterBar extends StatelessWidget {
  const _CategoryFilterBar({
    required this.categories,
    required this.selected,
    required this.onSelected,
    this.favCount = 0,
    this.recentCount = 0,
  });

  final List<MediaCategory> categories;
  final String? selected;
  final ValueChanged<String?> onSelected;
  final int favCount;
  final int recentCount;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    return Container(
      height: 56,
      color: isDark ? const Color(0xFF0D0E12) : scheme.surface,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          _chip(
            scheme: scheme,
            label: 'Favoris',
            count: favCount,
            selected: selected == 'fav',
            onTap: () => onSelected('fav'),
          ),
          _chip(
            scheme: scheme,
            label: l.recentlyWatched,
            count: recentCount,
            selected: selected == 'recent',
            onTap: () => onSelected('recent'),
          ),
          for (final category in categories)
            _chip(
                scheme: scheme,
              label: category.name,
              count: category.count,
              selected: selected == category.id,
              onTap: () => onSelected(category.id),
            ),
        ],
      ),
    );
  }

  Widget _chip({
    required ColorScheme scheme,
    required String label,
    required bool selected,
    required VoidCallback onTap,
    int count = 0,
  }) {
    final isDark = scheme.brightness == Brightness.dark;
    final labelled = count > 0 ? '$label ($count)' : label;
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: Builder(builder: (chipContext) => TvFocus(
        onActivate: onTap,
        onFocusChange: (focused) {
          if (focused) {
            Scrollable.ensureVisible(
              chipContext,
              alignment: 0.5,
              duration: const Duration(milliseconds: 150),
            );
          }
        },
        child: ExcludeFocus(
          child: FilterChip(
          label: Text(labelled),
          selected: selected,
          onSelected: (_) => onTap(),
          backgroundColor:
              isDark ? const Color(0xFF16181E) : scheme.surfaceContainer,
          selectedColor:
              isDark ? const Color(0xFF2D224D) : scheme.primaryContainer,
          checkmarkColor:
              isDark ? const Color(0xFF8B5CF6) : scheme.onPrimaryContainer,
          labelStyle: TextStyle(
            color: isDark
                ? (selected ? const Color(0xFF8B5CF6) : Colors.white70)
                : (selected
                    ? scheme.onPrimaryContainer
                    : scheme.onSurfaceVariant),
            fontWeight: FontWeight.w700,
            fontSize: 12,
          ),
        ),
        ),
      ),),
    );
  }
}

/// Wrapper pour la Grille EPG avec chargement EPG par chaîne.
class _EpgGrid2DWrapper extends ConsumerStatefulWidget {
  final List<String> channels;
  final List<Channel> channelObjects;
  final EpgTimelineController timelineController;
  final void Function(EPGProgram program, Channel channel)? onProgramSelected;
  final Set<String> loadingChannels;
  final bool refreshing;
  final Future<void> Function() onRefresh;

  const _EpgGrid2DWrapper({
    super.key,
    required this.channels,
    required this.channelObjects,
    required this.timelineController,
    required this.loadingChannels,
    required this.refreshing,
    required this.onRefresh,
    this.onProgramSelected,
  });

  @override
  ConsumerState<_EpgGrid2DWrapper> createState() => _EpgGrid2DWrapperState();
}

class _EpgGrid2DWrapperState extends ConsumerState<_EpgGrid2DWrapper> {
  final Map<String, List<EPGProgram>> _epgData = {};

  /// Instant du dernier chargement réussi, affiché dans le bandeau de
  /// fraîcheur. `null` tant que rien n'a été chargé.
  DateTime? _lastLoadedAt;

  Future<void>? _initialLoad;

  @override
  void initState() {
    super.initState();
    _initialLoad = _loadAllEpg();
  }

  Future<void> _loadAllEpg() async {
    // 1. Un seul téléchargement XMLTV (le gros morceau), primé une fois via le
    // cache partagé avant de filtrer en parallèle.
    //
    // `ref` est lu ICI, avant toute suspension, comme le veut Riverpod.
    final api = ref.read(apiServiceProvider);
    final cache = ref.read(epgDataCacheProvider);
    final resolved = await safeAsync(
      () => cache.loadFull(api),
      context: '_loadAllEpg cache.loadFull',
    );

    // Le téléchargement XMLTV prend plusieurs secondes. La grille porte un
    // `key: ValueKey(category)`, donc changer de catégorie recrée cet State :
    // l'ancien `_loadAllEpg` se réveillait ici, DEMONTE, et son `ref.read`
    // de la ligne suivante levait « Using ref when a widget is about to or has
    // been unmounted is unsafe ». Chaque `_loadOne` de ce lot échouait, d'où
    // des lignes vides alors que le dump contenait les programmes.
    if (!mounted) return;

    // Journal de diagnostic d'ouverture : `debug`, pas `info`, car il part
    // vers logcat à chaque chargement d'écran et n'intéresse que le debug.
    LoggerService.instance.debug(
      'EPG: XMLTV chargé (${resolved.isSuccess ? 'ok' : 'échec'}), '
      '$widget.loadingChannels chaînes à résoudre',
    );

    // 2. Filtre en mémoire par lots : un seul setState par lot de chaînes,
    // au lieu d'un rebuild complet de la grille à chaque chaîne (ANR sinon).
    final byName = {for (final c in widget.channelObjects) c.name: c};
    const chunkSize = 8;
    final missingIds = <String>[];

    for (var i = 0; i < widget.channels.length; i += chunkSize) {
      final chunk = widget.channels.skip(i).take(chunkSize);
      final tasks = <Future<void>>[];
      final chunkResults = <String, List<EPGProgram>>{};
      for (final channelName in chunk) {
        if (widget.loadingChannels.contains(channelName)) continue;
        widget.loadingChannels.add(channelName);
        final channel = byName[channelName];
        if (channel == null) {
          widget.loadingChannels.remove(channelName);
          continue;
        }
        // Si le panel n'expose pas d'identifiant EPG, on tente le nom de la
        // chaîne : l'index XMLTV contient souvent cette forme exacte. Sans ce
        // repli, la ligne restait vide dans la grille.
        // `epgChannelId` peut contenir plusieurs candidats séparés par une
        // virgule (« stream_id,num:stream_id ») : le passer en entier comme
        // clé de provider ne pouvait donc jamais correspondre à l'index
        // XMLTV. On ne transmet que le premier candidat — `channelEpgProvider`
        // essaie de lui-même toutes les formes.
        final epgId = channel.primaryEpgChannelId.isNotEmpty
            ? channel.primaryEpgChannelId
            : channelName;
        tasks.add(
          _loadOne(
            channelName,
            channel,
            epgId,
            chunkResults,
            missingIds,
          ),
        );
      }
      await Future.wait(tasks);
      if (!mounted) return;
      setState(() => _epgData.addAll(chunkResults));
    }

    // 2 bis. Bilan mesuré, pas deviné : `inWindow.isEmpty` est la seule source
    // fiable pour distinguer un programme trouvé d'un bloc de trou, car un
    // bloc comblé porte lui aussi un titre.
    final total = widget.channels.length;
    final missing = missingIds.length;
    if (mounted) setState(() {});

    LoggerService.instance.debug(
      'EPG: $total chaînes, ${total - missing} avec programmes, '
      '$missing sans (aucun programme dans la fenêtre) — ${_epgData.length} '
      'lignes construites.${missingIds.isEmpty ? '' : ' Sans résultat pour : '
          '${missingIds.take(8).join(', ')}'}',
    );

    if (mounted) {
      // `cache` est lu AVANT toute suspension (règle Riverpod) : on relit son
      // horodatage local plutôt que de repasser par `ref`.
      setState(() => _lastLoadedAt = cache.fetchedAt);
    }
  }

  Future<void> _loadOne(
    String channelName,
    Channel channel,
    String epgId,
    Map<String, List<EPGProgram>> out,
    List<String> missingIds,
  ) async {
    final result = await safeAsync(
      // Variante GRILLE : programmes passés compris. La barre du lecteur ne veut
      // que « en cours / à venir », mais la grille représente une journée
      // entière — lui servir du « à venir » laissait la matinée vide, comblée par
      // des blocs de trou alors que les données existaient dans le dump.
      () => ref.read(channelEpgWindowProvider(epgId).future),
      context: '_loadOne channelEpgWindowProvider',
    );
    if (!mounted) {
      widget.loadingChannels.remove(channelName);
      return;
    }
    if (result.isSuccess) {
      // Fenêtre de la journée : minuit → minuit, et une seule définition pour
      // toute l'application.
      //
      // La grille commençait à « maintenant moins 1 h », ce qui décalait tout
      // d'une heure par rapport au Replay (00:00 → 24 h) : deux définitions de la
      // même journée, donc deux heures différentes pour un même programme. La
      // spec est nette — T_start = 00:00, T_end = T_start + 24 h.
      final window = EpgDayWindow.ofNow();
      final windowStart = window.start;
      final windowEnd = window.end;
      final windowStartSec = windowStart.millisecondsSinceEpoch ~/ 1000;
      final windowEndSec = windowEnd.millisecondsSinceEpoch ~/ 1000;
      final inWindow = EPGSearchEngine.getProgramsInWindow(
        result.valueOrNull!,
        windowStartSec,
        windowEndSec,
      );
      // Comblement des trous : l'axe de la grille est continu, donc une absence
      // de données doit être un bloc, pas un blanc. Sans lui, un trou de 40 min
      // se lisait comme un programme manquant et décalait la lecture de l'axe.
      out[channelName] = EpgGapFiller.fill(
        programs: inWindow,
        windowStart: windowStart,
        windowEnd: windowEnd,
        channelId: channel.id,
      );
      // Programme « vrai » = au moins un programme dans la fenêtre. Un bloc de
      // trou a lui aussi un titre, donc compter les titres non vides
      // compterait les comblements comme des programmes : c'est ce qui donne
      // l'illusion d'une grille « peuplée » alors que rien n'a été trouvé.
      if (inWindow.isEmpty) {
        missingIds.add('${channel.name}→$epgId');
      }
    } else {
      missingIds.add('${channel.name}→$epgId(erreur)');
      LoggerService.instance
          .warning('_loadOne failed', error: result.errorOrNull);
    }
    if (mounted) {
      widget.loadingChannels.remove(channelName);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _EpgFreshnessBar(
          loadedAt: _lastLoadedAt,
          refreshing: widget.refreshing,
          onRefresh: widget.onRefresh,
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: widget.onRefresh,
            child: EpgGrid2DView(
              channels: widget.channels,
              epgData: _epgData,
              isTv: ref.watch(tvModeProvider),
              pixelsPerMinute: EpgTimelineController.defaultPixelsPerMinute,
              replayChannels: {
                for (final c in widget.channelObjects)
                  if (c.supportsReplay) c.name,
              },
              loadingChannels: widget.loadingChannels,
              onProgramTap: (program, channelName) {
                final channel = widget.channelObjects
                    .firstWhere((c) => c.name == channelName);
                widget.onProgramSelected?.call(program, channel);
              },
              onChannelTap: (channelName) {
                // Invalidate EPG cache on zap to free memory
                ref.read(epgDataCacheProvider).invalidate();
                final channel = widget.channelObjects
                    .firstWhere((c) => c.name == channelName);
                openEpgPlayer(context, PlayerRouteData(
                    streamUrl: channel.streamUrl,
                    title: channel.name,
                    channels: widget.channelObjects,
                    index: widget.channelObjects.indexOf(channel),
                    contentType: PlaybackContentType.live,
                  ),
                );
              },
              onChannelLongPress: (channelName) {
                final channel = widget.channelObjects
                    .firstWhere((c) => c.name == channelName);
                if (channel.supportsReplay) {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => CatchUpScreen(channel: channel),
                    ),
                  );
                }
              },
              // Use shared timeline controller
              timelineController: widget.timelineController,
            ),
          ),
        ),
      ],
    );
  }
}

/// Bandeau de fraîcheur de l'EPG, avec bouton de rafraîchissement forcé.
///
/// Répond à deux manques constatés : rien n'indiquait QUAND les données
/// avaient été chargées, et « tirer pour rafraîchir » servait le cache mémoire
/// sans jamais retélécharger — donc sans effet visible ni explication.
class _EpgFreshnessBar extends StatelessWidget {
  const _EpgFreshnessBar({
    required this.loadedAt,
    required this.refreshing,
    required this.onRefresh,
  });

  final DateTime? loadedAt;
  final bool refreshing;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final at = loadedAt;
    final String label;
    final Color color;
    if (refreshing) {
      label = l.updating;
      color = const Color(0xFF8B5CF6);
    } else if (at == null) {
      label = l.epgNoDataTitle;
      color = isDark ? Colors.white38 : scheme.onSurfaceVariant;
    } else {
      final time = MaterialLocalizations.of(context)
          .formatTimeOfDay(TimeOfDay.fromDateTime(at));
      label = '${l.homeRefreshDone} $time';
      color = isDark ? Colors.white54 : scheme.onSurfaceVariant;
    }

    return Container(
      height: 32,
      padding: const EdgeInsets.only(left: 12, right: 4),
      color: isDark ? const Color(0xFF13151B) : scheme.surfaceContainer,
      child: Row(
        children: [
          if (refreshing)
            const SizedBox(
              width: 12,
              height: 12,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else
            Icon(Icons.cloud_done_outlined, size: 14, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: color, fontSize: 11),
            ),
          ),
          TvFocus(
            onActivate: refreshing ? null : () => onRefresh(),
            child: IconButton(
              icon: const Icon(Icons.refresh_rounded, size: 18),
              color: isDark ? Colors.white70 : scheme.onSurfaceVariant,
              tooltip: l.refreshAction,
              onPressed: refreshing ? null : () => onRefresh(),
            ),
          ),
        ],
      ),
    );
  }
}

/// Section en-tête EPG unifiée : affiche [EpgHeadbar] pour la chaîne ciblée
/// dans la grille (row temps + toolbar du bas).
///
/// - Chaîne ciblée : cliquée dans la colonne de gauche de la grille
///   ([EpgTimelineController.targetedChannel]).
/// - Programme en cours / suivant : calculés via la recherche dichotomique
///   (O(log N)) sur l'EPG chargé par [channelEpgProvider].
class _EpgHeadbarSection extends ConsumerWidget {
  const _EpgHeadbarSection({
    required this.channels,
    required this.controller,
  });

  final List<Channel> channels;
  final EpgTimelineController controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    return ValueListenableBuilder<String?>(
      valueListenable: controller.targetedChannel,
      builder: (context, channelName, _) {
        if (channelName == null) {
          // Aucune chaîne ciblée : bandeau discret au lieu d'une headbar vide.
          return Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            color: isDark ? const Color(0xFF13151B) : scheme.surfaceContainer,
            alignment: Alignment.centerLeft,
            child: Row(
              children: [
                Icon(
                  Icons.live_tv,
                  color: isDark ? Colors.white38 : scheme.onSurfaceVariant,
                  size: 16,
                ),
                const SizedBox(width: 8),
                Text(
                  l.epgSelectChannelHint,
                  style: TextStyle(
                    color: isDark ? Colors.white38 : scheme.onSurfaceVariant,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          );
        }

        final channel = _byName[channelName];
        if (channel == null) {
          return const SizedBox.shrink();
        }
        return EpgHeadbar(
          key: ValueKey(channel.id),
          type: EpgHeadbarType.live,
          channel: channel,
          isLive: true,
          isFavorite: _isFavorite(ref, 'live', channel),
          currentProgram: ref
              .watch(channelEpgProvider(channel.primaryEpgChannelId))
              .maybeWhen(
                data: (programs) => epgCurrentProgram(programs, DateTime.now()),
                orElse: () => null,
              ),
          nextProgram: ref
              .watch(channelEpgProvider(channel.primaryEpgChannelId))
              .maybeWhen(
                data: (programs) => epgNextProgram(programs, DateTime.now()),
                orElse: () => null,
              ),
          onPlay: () {
            openEpgPlayer(context, PlayerRouteData(
                streamUrl: channel.streamUrl,
                title: channel.name,
                channels: channels,
                index: channels.indexOf(channel),
                contentType: PlaybackContentType.live,
              ),
            );
          },
          onFavoriteToggle: () {
            final entry = FavoriteEntry(
              type: ContentType.live,
              id: channel.id,
              title: channel.name,
              posterUrl: channel.logoUrl,
              subtitle: channel.groupLabel,
              streamUrl: channel.streamUrl,
            );
            ref.read(favoritesProvider.notifier).toggle(entry);
          },
          onInfo: () {
            final programs =
                ref.read(channelEpgProvider(channel.primaryEpgChannelId)).value;
            final current = programs == null
                ? null
                : epgCurrentProgram(programs, DateTime.now());
            if (current != null) {
              _showProgramBottomSheet(context, current, channel);
            } else {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(l.noProgramInfoAvailable),
                  duration: const Duration(seconds: 2),
                ),
              );
            }
          },
        );
      },
    );
  }

  Map<String, Channel> get _byName => {for (final c in channels) c.name: c};

  bool _isFavorite(WidgetRef ref, String type, Channel channel) {
    final favorites = ref.watch(favoritesProvider);
    // Clé canonique alignée sur FavoritesNotifier (profil courant).
    final profile = ref.watch(currentProfileProvider);
    final key = profile == null || profile.id.isEmpty
        ? '$type:${channel.id}'
        : '${profile.id}:$type:${channel.id}';
    return favorites.containsKey(key);
  }

  Future<void> _showProgramBottomSheet(
    BuildContext context,
    EPGProgram program,
    Channel channel,
  ) async {
    final scheme = Theme.of(context).colorScheme;
    final watchFocus = FocusNode();

    void watch() {
      Navigator.pop(context);
      openEpgPlayer(context, PlayerRouteData(
          streamUrl: channel.streamUrl,
          title: channel.name,
          channels: channels,
          index: channels.indexOf(channel),
          contentType: PlaybackContentType.live,
        ),
      );
    }

    await showModalBottomSheet(
      context: context,
      backgroundColor: scheme.brightness == Brightness.dark
          ? const Color(0xFF16181E)
          : scheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              program.title,
              style: TextStyle(
                color: scheme.onSurface,
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              '${_hhmm(program.start)} - ${_hhmm(program.end)}',
              style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 14),
            ),
            if (program.description.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text(
                program.description,
                style: TextStyle(
                  color: scheme.onSurfaceVariant,
                  fontSize: 14,
                ),
              ),
            ],
            const SizedBox(height: 24),
            Focus(
              focusNode: watchFocus,
              onKeyEvent: (node, event) {
                if (event is KeyDownEvent &&
                    (event.logicalKey == LogicalKeyboardKey.enter ||
                        event.logicalKey == LogicalKeyboardKey.select ||
                        event.logicalKey == LogicalKeyboardKey.gameButtonA)) {
                  watch();
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: FilledButton.icon(
                icon: const Icon(Icons.play_arrow),
                label: Text(AppLocalizations.of(context).epgWatchChannel(channel.name)),
                onPressed: watch,
              ),
            ),
          ],
        ),
      ),
    );
    watchFocus.dispose();
  }

  String _hhmm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:'
      '${t.minute.toString().padLeft(2, '0')}';
}
