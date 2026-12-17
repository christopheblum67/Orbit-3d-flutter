part of 'epg_screen.dart';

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
