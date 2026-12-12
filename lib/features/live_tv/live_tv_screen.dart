import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:orbit_3d_flutter/core/widgets/directional_focus_boundary.dart';
import 'package:orbit_3d_flutter/core/utils/device_type.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:orbit_3d_flutter/core/hardware/player_config.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_focus.dart'
    show tvModeNotifierProvider;
import 'package:orbit_3d_flutter/services/player_crash_guard.dart';
import 'package:orbit_3d_flutter/models/category.dart';
import 'package:orbit_3d_flutter/models/channel.dart';
import 'package:orbit_3d_flutter/features/live_tv/widgets/channel_browse_view.dart';
import 'package:orbit_3d_flutter/features/live_tv/widgets/channel_grid_card.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/providers/device_profile_provider.dart';
import 'package:orbit_3d_flutter/providers/advanced_settings_provider.dart';
import 'package:orbit_3d_flutter/providers/favorites_provider.dart';
import 'package:orbit_3d_flutter/providers/recently_watched_provider.dart';
import 'package:orbit_3d_flutter/core/widgets/widgets.dart';
import 'package:orbit_3d_flutter/core/widgets/catalog_preview_grid.dart';
import 'package:orbit_3d_flutter/services/catalog_preview_cache.dart';
import 'package:orbit_3d_flutter/core/widgets/dpad_search_field.dart';
import 'package:orbit_3d_flutter/core/utils/logger_service.dart';
import 'package:orbit_3d_flutter/services/stream_helpers.dart'
    as stream_helpers;
import 'package:orbit_3d_flutter/services/stream_prewarm_service.dart';
import 'package:orbit_3d_flutter/services/user_friendly_error.dart';
import 'package:orbit_3d_flutter/models/favorite_entry.dart';
import 'package:orbit_3d_flutter/features/player/player_screen.dart';
import 'package:orbit_3d_flutter/features/live_tv/channel_groups.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';

class LiveTvScreen extends ConsumerStatefulWidget {
  const LiveTvScreen({super.key});

  @override
  ConsumerState<LiveTvScreen> createState() => _LiveTvScreenState();
}

class _LiveTvScreenState extends ConsumerState<LiveTvScreen> {
  String _selectedGroup = '';

  /// Chaîne ouverte dans la vue de navigation (aperçu live + EPG), ou `null`
  /// quand on est sur la grille.
  ///
  /// Choisir une chaîne dans la grille fait CHANGER L'AFFICHAGE : on passe
  /// d'un coup sur la vue à deux zones (liste des chaînes de la catégorie à
  /// gauche, diffusion en cours et EPG à droite). Le retour arrière ramène à la
  /// grille — c'est donc là, et seulement là, qu'on change de catégorie.
  Channel? _browsingChannel;

  /// Chaîne sélectionnée dans la vue de navigation, pour le cas où la chaîne
  /// ouverte quitte le groupe courant (changement de catégorie).
  Channel? _browsingSelected;

  /// Vrai tant que le lecteur plein écran recouvre cette route : l'aperçu live
  /// reste monté dessous et doublerait sinon le flux (et le son).
  bool _playerOpen = false;
  String? _gridFocusId;
  int _focusNonce = 0;
  final TextEditingController _searchController = TextEditingController();
  String _search = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final channelsAsync = ref.watch(liveChannelsProvider);
    final favoriteEntries = ref.watch(favoritesProvider);
    final recentEntries = ref.watch(recentlyWatchedProvider);
    return Scaffold(
      appBar: AppBar(
        leading: _browsingChannel != null
            // En navigation, le retour remonte d'un cran vers la grille. Depuis
            // la grille, il quitte l'écran : deux destinations distinctes pour
            // deux écrans distincts, et non un retour qui sort de Live TV
            // pendant qu'on regarde l'aperçu d'une chaîne.
            ? IconButton(
                icon: const Icon(Icons.arrow_back_rounded),
                tooltip: l.liveBackToChannels,
                onPressed: _closeBrowse,
              )
            : context.canPop()
                ? IconButton(
                    icon: const Icon(Icons.arrow_back_rounded),
                    tooltip:
                        MaterialLocalizations.of(context).backButtonTooltip,
                    onPressed: () => context.pop(),
                  )
                : null,
        centerTitle: false,
        title: OrbitAppBarTitle(
          l.liveTv,
          trailing: _browsingChannel != null
              ? null
              : DpadSearchField(
                  controller: _searchController,
                  hint: l.searchChannel,
                  onChanged: (value) => setState(() => _search = value),
                ),
        ),
        actions: [
          IconButton(
            tooltip: l.refreshAction,
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => ref.read(epgDataCacheProvider).forceRefresh(
                  ref.read(apiServiceProvider),
                ),
          ),
          IconButton(
            tooltip: l.epgGuideTv,
            icon: const Icon(Icons.timeline),
            onPressed: () => context.push('/epg'),
          ),
        ],
      ),
      // Le retour SYSTÈME (bouton matériel, geste) doit ramener à la grille
      // quand la vue d'aperçu est ouverte, exactement comme le bouton de la
      // barre d'outils.
      //
      // L'aperçu étant dessiné DANS la route Live TV, un `pop` le faisait
      // sortir de l'écran : le retour perdait la grille et ses catégories, ce
      // qui donnait l'impression d'une présentation différente.
      body: PopScope(
        canPop: _browsingChannel == null,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _closeBrowse();
        },
        child: TvSafeArea(
          minimum: EdgeInsets.zero,
          child: channelsAsync.when(
            data: (channels) {
              if (channels.isEmpty) {
                return EmptyState(
                  icon: Icons.live_tv_outlined,
                  title: l.noChannelsAvailable,
                  message: l.liveAddSourceHint,
                );
              }
              final groups = buildLiveChannelGroups(channels);
              saveCatalogPreview(ref, CatalogPreviewKind.live, [
                for (final c in channels.take(CatalogPreviewCache.maxItems))
                  CatalogPreviewItem(
                    id: c.id,
                    title: c.name,
                    imageUrl: c.logoUrl,
                    number: c.orderNum,
                  ),
              ]);
              final grouped = groups.length > 1 || groups.first.name.isNotEmpty;
              final favIds = favoriteEntries.values
                  .where((e) => e.type == ContentType.live)
                  .map((e) => e.id)
                  .toSet();
              final liveRecentIds = recentEntries.values
                  .where((e) => e.type == ContentType.live)
                  .map((e) => e.id)
                  .toSet();
              final categoryGroups = _groupToCategories(
                groups,
                l: l,
                totalCount: channels.length,
                favCount: channels.where((c) => favIds.contains(c.id)).length,
                recentCount:
                    channels.where((c) => liveRecentIds.contains(c.id)).length,
              );

              final List<Channel> visibleChannels;
              // Résolution du contenu d'une catégorie. Extraite en fonction parce
              // que les flèches de la vue de navigation en ont besoin aussi :
              // changing de catégorie sans repasser par la grille doit charger la
              // même liste que la grille.
              List<Channel> channelsFor(String group) {
                if (group == 'fav') {
                  return channels.where((c) => favIds.contains(c.id)).toList();
                }
                if (group == 'recent') {
                  return channels
                      .where((c) => liveRecentIds.contains(c.id))
                      .toList();
                }
                if (!grouped) return groups.first.channels;
                if (group.isEmpty) {
                  return [for (final g in groups) ...g.channels];
                }
                if (group.startsWith('g')) {
                  final index = int.tryParse(group.substring(1));
                  return (index != null && index >= 0 && index < groups.length)
                      ? groups[index].channels
                      : const <Channel>[];
                }
                return const <Channel>[];
              }

              visibleChannels = channelsFor(_selectedGroup);

              // Vue de navigation : elle prime sur la grille, et se referme au
              // retour arrière.
              final browsing = _browsingChannel;
              if (browsing != null && visibleChannels.isNotEmpty) {
                final selected = _browsingSelected ?? browsing;
                final previousCategory =
                    _stepCategory(categoryGroups, _selectedGroup, -1);
                final nextCategory =
                    _stepCategory(categoryGroups, _selectedGroup, 1);
                final currentCategory = categoryGroups
                    .firstWhere(
                      (c) => c.id == _selectedGroup,
                      orElse: () => categoryGroups.first,
                    )
                    .name;
                return ChannelBrowseView(
                  key: ValueKey('browse-$_focusNonce'),
                  channels: visibleChannels,
                  selected: visibleChannels.any((c) => c.id == selected.id)
                      ? selected
                      : visibleChannels.first,
                  onSelect: (c) => setState(() => _browsingSelected = c),
                  onWatch: () => _openPlayer(visibleChannels, groups, selected),
                  onBack: _closeBrowse,
                  categoryName: currentCategory,
                  previewActive: !_playerOpen,
                  onPreviousCategory: previousCategory == null
                      ? null
                      : () => _goToCategory(previousCategory, channelsFor),
                  onNextCategory: nextCategory == null
                      ? null
                      : () => _goToCategory(nextCategory, channelsFor),
                );
              }

              final gridFocusId = _gridFocusId;
              if (gridFocusId != null) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  _gridFocusId = null;
                });
              }
              final query = _search.trim().toLowerCase();
              final filteredChannels = query.isEmpty
                  ? visibleChannels
                  : visibleChannels
                      .where((c) => c.name.toLowerCase().contains(query))
                      .toList();
              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (grouped && categoryGroups.isNotEmpty)
                    CategoriesRail(
                      categories: categoryGroups,
                      selectedId: _selectedGroup,
                      focusSelectedOnMount: _gridFocusId == null &&
                          ref.read(tvModeNotifierProvider).enabled,
                      onSelected: (id) => setState(() {
                        _selectedGroup = id;
                        // Changer de catégorie referme la vue de navigation :
                        // celle-ci est attachée à une catégorie, pas au catalogue.
                        _browsingChannel = null;
                        _browsingSelected = null;
                      }),
                    ),
                  Expanded(
                    child: Column(
                      children: [
                        Expanded(
                          child: filteredChannels.isEmpty
                              ? EmptyState(
                                  icon: Icons.live_tv_outlined,
                                  title: query.isNotEmpty
                                      ? l.liveNoChannelFound
                                      : _selectedGroup == 'fav'
                                          ? l.noFavoriteChannels
                                          : _selectedGroup == 'recent'
                                              ? l.liveNoRecentChannel
                                              : l.liveNoChannelInGroup,
                                  message: query.isNotEmpty
                                      ? l.liveTryAnotherSearch
                                      : _selectedGroup == 'fav'
                                          ? l.liveFavoriteHint
                                          : _selectedGroup == 'recent'
                                              ? l.liveRecentHint
                                              : l.liveEmptyGroupHint,
                                )
                              : DirectionalFocusBoundary(
                                  lockedAxis: Axis.vertical,
                                  child: LayoutBuilder(
                                    builder: (context, box) => GridView.builder(
                                    key: ValueKey('grid-$_focusNonce'),
                                    controller: gridFocusId == null
                                        ? null
                                        : ScrollController(
                                            initialScrollOffset: _gridOffsetFor(
                                              filteredChannels.indexWhere(
                                                (c) => c.id == gridFocusId,
                                              ),
                                              box.maxWidth,
                                              context.isTv,
                                            ),
                                          ),
                                    padding: channelGridPadding,
                                    // Delegate partagé avec le Replay : même tuile, même
                                    // taille sur les deux écrans.
                                    gridDelegate: channelGridDelegate(
                                      isTv: context.isTv,
                                    ),
                                    itemCount: filteredChannels.length,
                                    itemBuilder: (context, index) {
                                      final channel = filteredChannels[index];
                                      return ChannelGridCard(
                                        name: channel.name,
                                        logoUrl: channel.logoUrl,
                                        badgeNumber: channel.orderNum,
                                        favoriteEntry: FavoriteEntry(
                                          type: ContentType.live,
                                          id: channel.id,
                                          title: channel.name,
                                          posterUrl: channel.logoUrl,
                                          subtitle: channel.groupLabel,
                                          streamUrl: channel.streamUrl,
                                        ),
                                        autofocus: channel.id == gridFocusId,
                                        onTap: () => _openChannel(channel),
                                        onFocus: () =>
                                            unawaited(_prewarm(channel)),
                                      );
                                    },
                                  ),
                                  ),
                                ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
            loading: () => CatalogPreviewLoading(
              kind: CatalogPreviewKind.live,
              message: l.liveLoadingHint,
            ),
            error: (err, _) => ErrorState(
              icon: Icons.live_tv_outlined,
              title: l.channelsUnavailable,
              message: userFriendlyError(err),
              onRetry: () => ref.invalidate(liveChannelsAllProvider),
            ),
          ),
        ),
      ),
    );
  }

  static List<MediaCategory> _groupToCategories(
    List<ChannelGroup> groups, {
    required AppLocalizations l,
    required int totalCount,
    required int favCount,
    required int recentCount,
  }) {
    final categories = <MediaCategory>[
      MediaCategory(id: '', name: l.catalogAll, count: totalCount),
      MediaCategory(id: 'fav', name: l.favorites, count: favCount),
      MediaCategory(id: 'recent', name: l.recentlyWatched, count: recentCount),
      for (var i = 0; i < groups.length; i++)
        MediaCategory(
          id: 'g$i',
          name: groups[i].name.isEmpty ? l.catalogUngrouped : groups[i].name,
          count: groups[i].channels.length,
        ),
    ];
    return categories;
  }

  /// Décalage de défilement approximatif pour amener la rangée de [index] dans
  /// la zone construite, afin que son focus automatique puisse s'appliquer.
  double _gridOffsetFor(int index, double width, bool isTv) {
    if (index < 0) return 0;
    final inner = width - 16;
    final cols = isTv ? 5 : (inner / 133).ceil().clamp(1, 100);
    final spacing = isTv ? 20.0 : 8.0;
    final tileW = (inner - spacing * (cols - 1)) / cols;
    final rowH = tileW / 0.67 + spacing;
    final row = index ~/ cols;
    return row > 1 ? (row - 1) * rowH : 0;
  }

  /// Ferme la vue de navigation et revient à la grille.
  void _closeBrowse() {
    setState(() {
      _browsingChannel = null;
      _browsingSelected = null;
    });
  }

  /// Catégorie vers laquelle pointer la flèche, en ignorant les catégories
  /// vides — sinon le pas pouvait atterrir sur « Favoris » sans rien dedans.
  ///
  /// Renvoie `null` quand il n'existe aucune autre catégorie àillede, ce qui
  /// fait disparaître la flèche plutôt que de la laisser inerte.
  static String? _stepCategory(
    List<MediaCategory> categories,
    String currentId,
    int delta,
  ) {
    if (categories.length < 2) return null;
    final index = categories.indexWhere((c) => c.id == currentId);
    if (index < 0) return null;
    for (var step = 1; step <= categories.length; step++) {
      // En Dart, `%` avec un diviseur positif donne toujours un reste positif :
      // le parcours arrière est donc correct sans correction manuelle.
      final candidate = categories[(index + delta * step) % categories.length];
      if (candidate.count > 0) return candidate.id;
    }
    return null;
  }

  /// Change de catégorie depuis la vue de navigation, SANS repasser par la
  /// grille : c'est précisément ce que les flèches évitent.
  ///
  /// La chaîne affichée appartient rarement à la nouvelle catégorie, donc on
  /// libère la sélection : l'aperçu et l'EPG repartent sur la première chaîne
  /// du groupe, et celle-ci est préchauffée.
  void _goToCategory(String id, List<Channel> Function(String) channelsFor) {
    final target = channelsFor(id);
    setState(() {
      _selectedGroup = id;
      _browsingSelected = null;
    });
    if (target.isNotEmpty) unawaited(_prewarm(target.first));
  }

  /// Précharge le flux au curseur : le contrôleur créé en amont est moins cher
  /// à démarrer qu'un contrôleur neuf.
  ///
  /// Le profil media3 est poussé AVANT la création du contrôleur : la config
  /// est lue à la construction de l'ExoPlayer, donc un préchauffage lancé sans
  /// ce `push` figerait des seuils par défaut (tampons de 50 s, pas de plafond
  /// de résolution) sur le contrôleur que l'écran de lecture récupère ensuite —
  /// la première chaîne regardée après un démarrage d'application ignorait le
  /// profil de l'appareil.
  Future<void> _prewarm(Channel channel) async {
    // Sur TV, un lecteur préchauffé = un second décodeur matériel + un flux
    // ouvert ; c'est ce qui sature le décodeur Realtek et la mémoire.
    if (ref.read(tvModeNotifierProvider).enabled || PlayerCrashGuard.safeMode) {
      return;
    }
    try {
      await PlayerProfileService.pushForDevice(
        ref.read(deviceProfileProvider),
        live: true,
      );
    } catch (error) {
      LoggerService.instance.warning(
        'Live channel prewarm profile unavailable (${error.runtimeType})',
      );
    }
    if (!mounted) return;
    StreamPrewarmService.instance.prewarm(
      channel.streamUrl,
      stream_helpers.streamHeaders(channel.streamUrl),
    );
  }

  /// Choisir une chaîne fait CHANGER L'AFFICHAGE : on bascule sur la vue de
  /// navigation (liste des chaînes de la catégorie à gauche, diffusion en
  /// cours et EPG à droite), au lieu d'une feuille modale. La lecture
  /// plein écran y reste une action explicite.
  ///
  /// Lancer la lecture dès l'appui était un défaut d'usage inverse : le logo
  /// seul ne confirme pas la chaîne choisie, et un appui adjacent figeait la
  /// télé. La vue de navigation donne la confirmation visuelle (l'aperçu) sans
  /// imposer de geste supplémentaire.
  void _openChannel(Channel channel) {
    unawaited(_prewarm(channel));
    setState(() {
      _browsingChannel = channel;
      _browsingSelected = channel;
    });
  }

  Future<void> _openPlayer(
    List<Channel> visible,
    List<ChannelGroup> groups,
    Channel channel,
  ) async {
    // La liste de zapping est celle que l'utilisateur parcourt (favoris,
    // récents, catégorie), pas le groupe d'origine de la chaîne.
    var list = visible;
    if (!list.contains(channel)) {
      var groupIndex = -1;
      for (var i = 0; i < groups.length; i++) {
        if (groups[i].channels.contains(channel)) {
          groupIndex = i;
          break;
        }
      }
      list = groupIndex >= 0 ? groups[groupIndex].channels : <Channel>[channel];
    }
    final index = list.indexOf(channel);
    setState(() => _playerOpen = true);
    await context.push(
      '/player',
      extra: PlayerRouteData(
        streamUrl: channel.streamUrl,
        title: channel.name,
        channels: list,
        index: index,
        contentType: PlaybackContentType.live,
        favorite: FavoriteEntry(
          type: ContentType.live,
          id: channel.id,
          title: channel.name,
          posterUrl: channel.logoUrl,
          subtitle: channel.groupLabel,
          streamUrl: channel.streamUrl,
        ),
      ),
    );
    if (!mounted) return;
    // Le zapping dans le lecteur change de chaîne : la dernière regardée est
    // la plus récente de l'historique, pas celle qu'on avait ouverte.
    final lastId = (ref
                .read(recentlyWatchedProvider)
                .values
                .where((e) => e.type == ContentType.live)
                .toList()
              ..sort((a, b) => b.watchedAt.compareTo(a.watchedAt)))
            .map((e) => e.id)
            .firstOrNull ??
        channel.id;
    Channel? last;
    var lastGroup = '';
    for (var i = 0; i < groups.length && last == null; i++) {
      for (final c in groups[i].channels) {
        if (c.id == lastId) {
          last = c;
          lastGroup = 'g$i';
          break;
        }
      }
    }
    final grouped = groups.length > 1 || groups.first.name.isNotEmpty;
    setState(() {
      _playerOpen = false;
      if (last != null) {
        _selectedGroup = grouped ? lastGroup : '';
        // Retour sur la grille, dans la bonne catégorie, avec le focus sur
        // la dernière chaîne regardée.
        _browsingChannel = null;
        _browsingSelected = null;
        _gridFocusId = last.id;
        _focusNonce++;
      }
    });
  }
}
