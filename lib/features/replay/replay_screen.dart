import 'package:material_ui/material_ui.dart';
import 'package:orbit_3d_flutter/core/widgets/directional_focus_boundary.dart';
import 'package:orbit_3d_flutter/core/utils/device_type.dart';

import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:orbit_3d_flutter/core/widgets/categories_rail.dart';
import 'package:orbit_3d_flutter/core/widgets/orbit_loading_cinematic.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_focus.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_focus_ring.dart';
import 'package:orbit_3d_flutter/core/widgets/orbit_logo_icon.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_safe_area.dart';
import 'package:orbit_3d_flutter/features/favorites/widgets/favorite_toggle.dart';
import 'package:orbit_3d_flutter/features/live_tv/channel_groups.dart';
import 'package:orbit_3d_flutter/features/live_tv/widgets/channel_grid_card.dart';
import 'package:orbit_3d_flutter/features/player/player_screen.dart';
import 'package:orbit_3d_flutter/models/category.dart';
import 'package:orbit_3d_flutter/models/channel.dart';
import 'package:orbit_3d_flutter/models/favorite_entry.dart';
import 'package:orbit_3d_flutter/models/replay_item.dart';
import 'package:orbit_3d_flutter/providers/advanced_settings_provider.dart';
import 'package:orbit_3d_flutter/providers/favorites_provider.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/providers/recently_watched_provider.dart';
import 'package:orbit_3d_flutter/services/api_service.dart';
import 'package:orbit_3d_flutter/services/user_friendly_error.dart';

/// Replay (catch-up) — navigation à deux niveaux.
///
/// ## Ce que le Replay n'est pas
///
/// Le Replay n'est pas la grille des programmes lue à l'envers. La grille
/// ([EPG (grille)]) décrit ce qui passe et ce qui va passer ; le Replay décrit
/// ce que le panel permet **de rattraper**, et cette information ne vit pas
/// dans la grille. Mesuré sur le panel du 30/09 : l'EPG global ne fournit
/// **aucun** programme rejouable (`epg=0`), parce qu'un guide TV est tourné
/// vers l'avenir. Confondre les deux donnait un écran vide.
///
/// ## Pourquoi deux écrans
///
/// Le catalogue annonce plus de 1400 chaînes réplayables, et le panel ne
/// publie le catch-up que chaîne par chaîne (`get_short_epg`, un appel). Tout
/// sonder en bloc — ce que faisait la sonde de 40 chaînes au démarrage —
/// déclenche une tempête de 429 qui fait échouer l'EPG, les Films et le Live
/// TV au passage. Le découpage en deux niveaux est donc une contrainte du
/// panel, pas un choix de présentation :
///
/// - **niveau 1** : les chaînes replayables, lues dans le catalogue déjà
///   chargé, groupées par pays. Aucun appel réseau ;
/// - **niveau 2** : les programmes d'une chaîne, un seul appel, au choix.
///
/// Le niveau 1 réutilise la tuile de chaîne du Live TV : c'est le même objet,
/// il doit avoir la même taille et la même apparence.
/// Fermeture du détail d'une chaîne, publiée par l'écran tant qu'une chaîne est
/// ouverte.
///
/// Le retour système est géré au niveau de la ROUTE ([WithBackHandling]) : un
/// `PopScope` posé dans l'écran n'y change rien, la route déclenche aussi sa
/// propre sortie. C'est donc le gestionnaire de la route ([handleReplayBack])
/// qui consulte ce notifier avant de quitter l'écran.
final replayDetailCloserProvider = Provider<ValueNotifier<VoidCallback?>>((ref) {
  final notifier = ValueNotifier<VoidCallback?>(null);
  ref.onDispose(notifier.dispose);
  return notifier;
});

/// Retour système du Replay : referme d'abord la chaîne ouverte (retour à la
/// grille), puis seulement quitte l'écran.
void handleReplayBack(BuildContext context, GoRouter router) {
  final container = ProviderScope.containerOf(context, listen: false);
  final closeDetail = container.read(replayDetailCloserProvider).value;
  if (closeDetail != null) {
    closeDetail();
  } else if (router.canPop()) {
    router.pop();
  } else {
    router.go('/home');
  }
}

class ReplayScreen extends ConsumerStatefulWidget {
  const ReplayScreen({super.key});

  @override
  ConsumerState<ReplayScreen> createState() => _ReplayScreenState();
}

class _ReplayScreenState extends ConsumerState<ReplayScreen> {
  late final ValueNotifier<VoidCallback?> _detailCloser;

  /// Chaîne ouverte au niveau 2, ou `null` au niveau 1.
  Channel? _selected;

  /// Catégorie du rail de la grille (vide = toutes). Elle vit ici, et non dans
  /// la grille : la grille est reconstruite à chaque retour du niveau 2, et la
  /// catégorie choisie se perdait.
  String _group = '';

  /// Chaîne à refocaliser au retour sur la grille : celle qu'on vient de
  /// quitter, pas la première.
  String? _returnFocusId;

  @override
  void initState() {
    super.initState();
    _detailCloser = ref.read(replayDetailCloserProvider);
  }

  @override
  void dispose() {
    _detailCloser.value = null;
    super.dispose();
  }

  void _open(Channel channel) {
    _detailCloser.value = _close;
    setState(() => _selected = channel);
  }

  void _close() {
    _detailCloser.value = null;
    setState(() {
      _returnFocusId = _selected?.id;
      _selected = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final channelsAsync = ref.watch(liveChannelsProvider);
    final selected = _selected;

    return Scaffold(
      appBar: selected == null
          ? AppBar(
              leading: TvFocus(
                onActivate: () =>
                    context.canPop() ? context.pop() : context.go('/home'),
                child: IconButton(
                  tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                  icon: const Icon(Icons.arrow_back_rounded),
                  onPressed: () =>
                      context.canPop() ? context.pop() : context.go('/home'),
                ),
              ),
              centerTitle: false,
              title: OrbitAppBarTitle(AppLocalizations.of(context).replay),
            )
          : null,
      // Le retour SYSTÈME (touche Retour de la télécommande, geste) ramène à la
      // grille de chaînes tant qu'une chaîne est ouverte : voir
      // [handleReplayBack], appelé par la route.
      body: TvSafeArea(
        minimum: EdgeInsets.zero,
        child: channelsAsync.when(
          loading: () => const Center(child: OrbitDelayedLoadingIndicator()),
          error: (err, _) => Center(child: Text(userFriendlyError(err))),
          data: (channels) {
            // Le catalogue est la seule source du niveau 1 : `supportsReplay`
            // vient de `get_live_streams`, déjà chargé pour le Live TV. Aucun
            // appel supplémentaire.
            final replayable = channels.where((c) => c.supportsReplay).toList();
            final open = selected;
            if (open == null) {
              if (replayable.isEmpty) {
                return const _NoReplayAtAll();
              }
              return _ChannelGrid(
                channels: replayable,
                onOpen: _open,
                selectedGroup: _group,
                onGroupChanged: (id) => setState(() => _group = id),
                returnFocusId: _returnFocusId,
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _ChannelBand(
                  channel: open,
                  onBack: _close,
                  onRefresh: () {
                    channelReplaysCache.invalidateChannel(open.id);
                    ref.invalidate(channelReplaysProvider(open.id));
                  },
                ),
                Expanded(child: _ChannelReplaysView(channel: open)),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// AucunReplay : le panel ne publie de catch-up sur aucune chaîne du
/// catalogue.
class _NoReplayAtAll extends StatelessWidget {
  const _NoReplayAtAll();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l = AppLocalizations.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.replay_rounded,
              size: 56,
              color: theme.colorScheme.outline,
            ),
            const SizedBox(height: 12),
            Text(l.replayNoAvailable, style: theme.textTheme.titleSmall),
            const SizedBox(height: 6),
            Text(
              l.replayNoChannels,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

/// Niveau 1 : les chaînes replayables, groupées par pays.
class _ChannelGrid extends ConsumerStatefulWidget {
  const _ChannelGrid({
    required this.channels,
    required this.onOpen,
    required this.selectedGroup,
    required this.onGroupChanged,
    this.returnFocusId,
  });

  final List<Channel> channels;
  final ValueChanged<Channel> onOpen;

  /// Catégorie du rail ; vide = toutes. Possédée par l'écran.
  final String selectedGroup;
  final ValueChanged<String> onGroupChanged;

  /// Chaîne qui reprend le focus (et le défilement) à l'ouverture de la grille :
  /// celle qu'on vient de quitter. `null` à la première arrivée.
  final String? returnFocusId;

  @override
  ConsumerState<_ChannelGrid> createState() => _ChannelGridState();
}

class _ChannelGridState extends ConsumerState<_ChannelGrid> {
  ScrollController? _scroll;

  String get _selectedGroup => widget.selectedGroup;

  @override
  void didUpdateWidget(covariant _ChannelGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedGroup != widget.selectedGroup &&
        (_scroll?.hasClients ?? false)) {
      _scroll!.jumpTo(0);
    }
  }

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final favoriteEntries = ref.watch(favoritesProvider);
    final recentEntries = ref.watch(recentlyWatchedProvider);

    final favIds = favoriteEntries.values
        .where((e) => e.type == ContentType.live)
        .map((e) => e.id)
        .toSet();
    final recentIds = recentEntries.values
        .where((e) => e.type == ContentType.live)
        .map((e) => e.id)
        .toSet();

    // Les groupes viennent du catalogue live, mais on ne retient que les
    // chaînes qui ont du replay : le rail ne propose pas de groupe vide.
    final groups = buildLiveChannelGroups(widget.channels);
    final grouped =
        groups.length > 1 || groups.firstOrNull?.name.isNotEmpty == true;

    final visible = _visible(
      widget.channels,
      groups: groups,
      favIds: favIds,
      recentIds: recentIds,
    );
    final categories = _categories(
      groups,
      l: AppLocalizations.of(context),
      replayIds: {for (final c in widget.channels) c.id},
      favIds: favIds,
      recentIds: recentIds,
    );
    final railVisible = grouped && categories.isNotEmpty;
    final returnId = widget.returnFocusId;
    final returnIndex = returnId == null
        ? -1
        : visible.indexWhere((channel) => channel.id == returnId);
    final tv = ref.read(tvModeNotifierProvider).enabled;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (railVisible)
          CategoriesRail(
            categories: categories,
            selectedId: _selectedGroup,
            // Comme le Live TV : à l'arrivée, le focus est sur le rail ; au
            // retour d'une chaîne, il est sur la chaîne.
            focusSelectedOnMount: tv && returnIndex < 0,
            onSelected: widget.onGroupChanged,
          ),
        Expanded(
          child: visible.isEmpty
              ? _EmptyCategory(groupId: _selectedGroup)
              : DirectionalFocusBoundary(
                  lockedAxis: Axis.vertical,
                  child: FocusTraversalGroup(
                    policy: OrderedTraversalPolicy(),
                    child: LayoutBuilder(
                      builder: (context, box) {
                        _scroll ??= ScrollController(
                          initialScrollOffset: channelGridOffsetFor(
                            returnIndex,
                            box.maxWidth,
                            context.isTv,
                          ),
                        );
                        return GridView.builder(
                          controller: _scroll,
                          padding: channelGridPadding,
                          // Même tuile que le Live TV : le Replay montre des
                          // chaînes, il doit les montrer comme le Live TV.
                          gridDelegate: channelGridDelegate(isTv: context.isTv),
                          itemCount: visible.length,
                          itemBuilder: (context, index) {
                            final channel = visible[index];
                            return ChannelGridCard(
                              name: channel.name,
                              logoUrl: channel.logoUrl,
                              badgeNumber: channel.orderNum,
                              autofocus: returnIndex >= 0
                                  ? index == returnIndex
                                  : index == 0 && !railVisible,
                              favoriteEntry: FavoriteEntry(
                                type: ContentType.live,
                                id: channel.id,
                                title: channel.name,
                                posterUrl: channel.logoUrl,
                                subtitle: channel.groupLabel,
                                streamUrl: channel.streamUrl,
                              ),
                              onTap: () => widget.onOpen(channel),
                            );
                          },
                        );
                      },
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  List<Channel> _visible(
    List<Channel> channels, {
    required List<ChannelGroup> groups,
    required Set<String> favIds,
    required Set<String> recentIds,
  }) {
    final List<Channel> visible;
    if (_selectedGroup == 'fav') {
      visible = channels.where((c) => favIds.contains(c.id)).toList();
    } else if (_selectedGroup == 'recent') {
      visible = channels.where((c) => recentIds.contains(c.id)).toList();
    } else if (_selectedGroup.startsWith('g')) {
      final index = int.tryParse(_selectedGroup.substring(1));
      if (index != null && index >= 0 && index < groups.length) {
        final ids = groups[index].channels.map((c) => c.id).toSet();
        visible = channels.where((c) => ids.contains(c.id)).toList();
      } else {
        visible = const [];
      }
    } else {
      visible = channels;
    }
    return visible
      ..sort((a, b) {
        final numA = a.orderNum > 0 ? a.orderNum : 1 << 30;
        final numB = b.orderNum > 0 ? b.orderNum : 1 << 30;
        return numA.compareTo(numB);
      });
  }

  /// Rail « Tous / Favoris / Récemment / pays », décompté sur les chaînes
  /// rejouables et non sur le catalogue complet.
  static List<MediaCategory> _categories(
    List<ChannelGroup> groups, {
    required AppLocalizations l,
    required Set<String> replayIds,
    required Set<String> favIds,
    required Set<String> recentIds,
  }) {
    return [
      MediaCategory(id: '', name: l.catalogAll, count: replayIds.length),
      MediaCategory(
        id: 'fav',
        name: l.favorites,
        count: replayIds.where(favIds.contains).length,
      ),
      MediaCategory(
        id: 'recent',
        name: l.recentlyWatched,
        count: replayIds.where(recentIds.contains).length,
      ),
      for (var i = 0; i < groups.length; i++)
        MediaCategory(
          id: 'g$i',
          name: groups[i].name.isEmpty ? l.catalogUngrouped : groups[i].name,
          count:
              groups[i].channels.where((c) => replayIds.contains(c.id)).length,
        ),
    ];
  }
}

/// Niveau 2 : les programmes rejouables d'UNE chaîne.
///
/// Un seul appel réseau, au montage ([channelReplaysProvider]). Le détail est
/// donc indisponible tant que la réponse n'est pas là, ce qui est le prix de
/// la fenêtre par compte : on ne peut pas lister 14 jours de toutes les chaînes
/// sans que le panel nous coupe.
class _ChannelReplaysView extends ConsumerWidget {
  const _ChannelReplaysView({required this.channel});

  final Channel channel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(channelReplaysProvider(channel.id));
    return async.when(
      loading: () => const Center(child: OrbitDelayedLoadingIndicator()),
      error: (err, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                userFriendlyError(err),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 12),
              FilledButton.tonal(
                onPressed: () =>
                    ref.invalidate(channelReplaysProvider(channel.id)),
                child: Text(AppLocalizations.of(context).retry),
              ),
            ],
          ),
        ),
      ),
      data: (items) => _ReplayDayView(channel: channel, items: items),
    );
  }
}

/// Bandeau de chaîne et commandes du détail replay.
class _ChannelBand extends StatelessWidget {
  const _ChannelBand({
    required this.channel,
    required this.onBack,
    required this.onRefresh,
  });

  final Channel channel;
  final VoidCallback onBack;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l = AppLocalizations.of(context);
    return Container(
      color: scheme.surfaceContainerHigh,
      padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
      child: Row(
        children: [
          TvFocusRing(
            circular: true,
            child: IconButton.filledTonal(
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              icon: const Icon(Icons.arrow_back_rounded),
              onPressed: onBack,
            ),
          ),
          const SizedBox(width: 8),
          if (channel.orderNum > 0) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: scheme.secondaryContainer,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                '.${channel.orderNum}',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: scheme.onSecondaryContainer,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  channel.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                if (channel.archiveDays > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      replayWindowBadgeLabel(l, channel),
                      style: theme.textTheme.labelSmall
                          ?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          TvFocusRing(
            circular: true,
            child: IconButton.filledTonal(
              tooltip: MaterialLocalizations.of(context)
                  .refreshIndicatorSemanticLabel,
              icon: const Icon(Icons.refresh),
              onPressed: onRefresh,
            ),
          ),
        ],
      ),
    );
  }
}

/// Fenêtre de replay du compte, en clair.
///
/// `catchup-days` / `tv_archive_duration` décrit ce que le compte permet
/// réellement. Sans elle à l'écran, un programme absent semblait cassé alors
/// que la limite venait du compte : l'utilisateur ne pouvait pas distinguer
/// « le panel ne publie rien » de « c'est plus vieux que mon abonnement ».
///
/// **Toujours exprimée en jours.** La source unique est
/// [ApiService.effectiveArchiveDays] : la durée annoncée par l'abonnement,
/// sinon le repli de 14 jours. L'ancienne version partait de
/// `channel.archiveDays` (brut) et, quand le panel ne renseignait rien,
/// retombait sur `archiveWindow(...).inHours` — soit « Replay 336 h » au lieu
/// de « Replay 14 j », en plus de diverger de `channelCatchUpProvider`.
String replayWindowBadgeLabel(AppLocalizations l, Channel channel) {
  final days = ApiService.effectiveArchiveDays(channel);
  if (days > 0) return l.replayWindowBadge(days);
  // Jamais atteint aujourd'hui (le repli vaut 14 j) : garde-fou qui évite
  // d'afficher « Replay 0 j » si le repli était mis à jour à 0.
  return l.replayWindowBadgeHours(ApiService.archiveWindow(channel).inHours);
}

/// Le détail : bandeau de chaîne, onglets de jours, puis les programmes du
/// jour en lignes de table.
class _ReplayDayView extends ConsumerStatefulWidget {
  const _ReplayDayView({required this.channel, required this.items});

  final Channel channel;
  final List<ReplayItem> items;

  @override
  ConsumerState<_ReplayDayView> createState() => _ReplayDayViewState();
}

class _ReplayDayViewState extends ConsumerState<_ReplayDayView> {
  /// Jour sélectionné. `null` tant que l'utilisateur n'a pas choisi : on part
  /// alors sur le jour le plus récent, qui est le cas d'usage dominant.
  DateTime? _selectedDay;

  bool _autofocusPending = true;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // Ordre chronologique ASCENDANT : la journée se lit comme une grille TV,
    // de 00:00 en haut à 23:59 en bas. L'ordre inverse (20:50, 20:45, 20:00…)
    // imposait de remonter la liste pour suivre l'heure.
    final sorted = [...widget.items]..sort(
        (a, b) => (a.startAt ?? a.startDate ?? DateTime(1900))
            .compareTo(b.startAt ?? b.startDate ?? DateTime(1900)),
      );

    // Regroupement par jour local.
    final byDay = <DateTime, List<ReplayItem>>{};
    for (final item in sorted) {
      final d = (item.startAt ?? item.startDate)?.toLocal();
      if (d == null) continue;
      byDay
          .putIfAbsent(DateTime(d.year, d.month, d.day), () => <ReplayItem>[])
          .add(item);
    }

    if (byDay.isEmpty) {
      // Le bandeau reste affiché même sans programme : c'est lui qui dit de
      // quelle chaîne il s'agit, et l'utilisateur vient de choisir cette
      // chaîne. Le faire disparaître avec la liste rendait l'écran vide sans
      // sujet.
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: _noProgram(theme, scheme)),
        ],
      );
    }

    // Le jour le plus récent reste le jour affiché par défaut (c'est le cas
    // d'usage dominant), mais les onglets se lisent de gauche à droite dans le
    // sens du temps : le plus ancien à gauche, aujourd'hui à droite. L'ordre
    // inverse — aujourd'hui, hier, avant-hier — se lisait à l'envers.
    final newestFirst = byDay.keys.toList()..sort((a, b) => b.compareTo(a));
    final active =
        newestFirst.contains(_selectedDay) ? _selectedDay! : newestFirst.first;
    final tabs = newestFirst;
    final items = byDay[active] ?? const <ReplayItem>[];
    final tv = ref.read(tvModeNotifierProvider).enabled;
    // Focus initial sur le jour affiché, une seule fois : une puce recréée par
    // le défilement ne doit pas reprendre le focus.
    final autofocusDay = tv && _autofocusPending;
    if (autofocusDay) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _autofocusPending = false;
      });
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ── Onglets de jours ─────────────────────────────────────────────
        SizedBox(
          height: 56,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            reverse: true,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            itemCount: tabs.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, i) {
              final day = tabs[i];
              final isActive = day == active;
              return TvFocusRing(
                borderRadius: 20,
                child: ChoiceChip(
                  // À l'arrivée sur une chaîne, le focus est sur le jour
                  // affiché : flèches gauche/droite pour changer de jour, bas
                  // pour les programmes.
                  autofocus: isActive && autofocusDay,
                  label: Text(_tabLabel(day)),
                  selected: isActive,
                  onSelected: (_) => setState(() => _selectedDay = day),
                  labelStyle: theme.textTheme.labelLarge?.copyWith(
                    color: isActive ? scheme.onSecondaryContainer : null,
                    fontWeight: isActive ? FontWeight.w700 : FontWeight.w400,
                  ),
                  selectedColor: scheme.secondaryContainer,
                  backgroundColor: scheme.surfaceContainerHighest,
                  side: BorderSide(
                    color: isActive
                        ? scheme.primary
                        : scheme.outlineVariant.withValues(alpha: 0.5),
                  ),
                ),
              );
            },
          ),
        ),
        const Divider(height: 1),
        // ── Programmes du jour sélectionné ───────────────────────────────
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            itemCount: items.length,
            itemBuilder: (context, i) => _ReplaySlotRow(
              slot: items[i],
              dayStamp: _stampPrefix(active),
            ),
          ),
        ),
      ],
    );
  }

  /// Préfixe de date commun à toutes les lignes d'un même jour : « sept. 12 ».
  String _stampPrefix(DateTime day) =>
      MaterialLocalizations.of(context).formatShortMonthDay(day);

  /// Message quand la chaîne n'a rien de rejouable.
  ///
  /// Les deux causes sont distinguées dans le texte : soit le panel ne publie
  /// rien pour cette chaîne, soit la fenêtre du compte ne couvre pas ce
  /// programme. Un « aucun replay » nu ne permettait aucune de ces réponses.
  Widget _noProgram(ThemeData theme, ColorScheme scheme) {
    final l = AppLocalizations.of(context);
    // La distinction « le panel ne publie rien » / « au-delà de la fenêtre »
    // reste portée par ce que l'abonnement annonce.
    final days = widget.channel.archiveDays;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.replay_rounded, size: 48, color: scheme.outline),
            const SizedBox(height: 12),
            Text(l.replayNoAvailable, style: theme.textTheme.titleSmall),
            const SizedBox(height: 6),
            Text(
              days > 0
                  ? l.replayNoneInArchiveDays(days)
                  : l.replayNonePublished,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  String _tabLabel(DateTime day) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final diff = today.difference(day).inDays;
    final l = AppLocalizations.of(context);
    if (diff == 0) return l.replayToday;
    if (diff == 1) return l.replayYesterday;
    return MaterialLocalizations.of(context)
        .formatShortMonthDay(day)
        .toUpperCase();
  }
}

/// Ligne ou carte D-pad qui teinte son fond tant qu'elle a le focus (en plus de
/// l'anneau de [TvFocus]) : le focus se lit d'un coup d'œil à distance.
class _FocusFill extends StatefulWidget {
  const _FocusFill({required this.onActivate, required this.builder});

  final VoidCallback onActivate;
  final Widget Function(BuildContext context, bool focused) builder;

  @override
  State<_FocusFill> createState() => _FocusFillState();
}

class _FocusFillState extends State<_FocusFill> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return TvFocus(
      onActivate: widget.onActivate,
      glow: false,
      focusScale: 1.02,
      onFocusChange: (focused) => setState(() => _focused = focused),
      child: widget.builder(context, _focused),
    );
  }
}

/// Une ligne de la table : titre, intervalle daté, description.
class _ReplaySlotRow extends StatelessWidget {
  const _ReplaySlotRow({required this.slot, this.dayStamp});

  final ReplayItem slot;

  /// Date du jour, préfixée aux horaires (« sept. 12, 10:45 »).
  final String? dayStamp;

  String _hhmm(DateTime? d) {
    if (d == null) return '';
    final l = d.toLocal();
    return '${l.hour.toString().padLeft(2, '0')}:'
        '${l.minute.toString().padLeft(2, '0')}';
  }

  /// « sept. 12, 10:45 - sept. 12, 11:25 », ou l'intervalle court si la date
  /// n'est pas connue.
  String get _range {
    final start = slot.startAt;
    final end = slot.endAt;
    if (start == null || end == null) {
      if (slot.startTime.isEmpty) return 'Replay disponible';
      return '${slot.startTime} - ${slot.endTime}';
    }
    final day = dayStamp ?? '';
    final s = day.isEmpty ? _hhmm(start) : '$day, ${_hhmm(start)}';
    final e = day.isEmpty ? _hhmm(end) : '$day, ${_hhmm(end)}';
    return '$s - $e';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // Une ligne = une carte pleine : le fond doit se lire sur l'écran, et se
    // teinter au focus en plus de l'anneau.
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: _FocusFill(
        onActivate: () => _play(context),
        builder: (context, focused) => Material(
          color: focused
              ? Color.alphaBlend(
                  scheme.primary.withValues(alpha: 0.16),
                  scheme.surfaceContainerHigh,
                )
              : scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            // Un seul arrêt de focus par ligne : celui de TvFocus. Un InkWell
            // focalisable doublait chaque ligne au D-pad (deux appuis).
            canRequestFocus: false,
            onTap: () => _play(context),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Titre d'abord, puis l'intervalle : l'ordre de la maquette.
                  // L'inverser donnait l'horaire comme une ligne d'en-tête et le
                  // titre comme une légende.
                  Text(
                    slot.title,
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _range,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (slot.description.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      slot.description,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                  if (slot.host.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Icon(
                          Icons.person_outline,
                          size: 14,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            slot.host,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        const Icon(
                          Icons.play_circle_outline_rounded,
                          size: 26,
                        ),
                        const SizedBox(width: 8),
                        FavoriteToggle(entry: _favoriteEntry, focusable: false),
                      ],
                    ),
                  ] else
                    Row(
                      children: [
                        const Spacer(),
                        const Icon(Icons.play_circle_outline_rounded, size: 26),
                        const SizedBox(width: 8),
                        FavoriteToggle(entry: _favoriteEntry, focusable: false),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Libellé de l'intervalle, repris par le bouton favori et par la lecture.
  String get _slotSubtitle => slot.startTime.isEmpty
      ? 'Replay disponible'
      : '${slot.startTime} - ${slot.endTime}';

  /// Entrée favorite du créneau.
  ///
  /// L'onglet Replay des favoris était vide : rien ne permetait d'y ajouter
  /// un replay, `ContentType.replay` n'étant créé que pour l'historique de
  /// lecture. Ce bouton est ce qui manquait.
  FavoriteEntry get _favoriteEntry => FavoriteEntry(
        type: ContentType.replay,
        id: slot.id,
        title: slot.title,
        subtitle: _slotSubtitle,
        streamUrl: slot.streamUrl,
      );

  void _play(BuildContext context) {
    final subtitle = _slotSubtitle;
    context.push(
      '/player',
      extra: PlayerRouteData(
        streamUrl: slot.streamUrl,
        title: slot.title,
        contentType: PlaybackContentType.replay,
        subtitle: subtitle,
        favorite: FavoriteEntry(
          type: ContentType.replay,
          id: slot.id,
          title: slot.title,
          subtitle: subtitle,
          streamUrl: slot.streamUrl,
        ),
      ),
    );
  }
}

/// État vide d'une catégorie du rail (favoris, récents, groupe vide).
class _EmptyCategory extends StatelessWidget {
  const _EmptyCategory({required this.groupId});

  final String groupId;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l = AppLocalizations.of(context);
    final (icon, title, message) = switch (groupId) {
      'fav' => (
          Icons.favorite_border_rounded,
          l.noFavoriteChannels,
          l.liveFavoriteHint,
        ),
      'recent' => (
          Icons.history_rounded,
          l.liveNoRecentChannel,
          l.liveRecentHint,
        ),
      _ => (
          Icons.live_tv_outlined,
          l.liveNoChannelInGroup,
          l.replayEmptyGroup,
        ),
    };
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 48, color: scheme.outline),
          const SizedBox(height: 12),
          Text(title, style: theme.textTheme.titleSmall),
          const SizedBox(height: 4),
          Text(
            message,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
