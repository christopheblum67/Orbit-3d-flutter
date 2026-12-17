part of 'epg_screen.dart';

/// Titre de l'AppBar du guide : « Guide TV » suivi de la fraîcheur des données.
///
/// Remplace l'ancienne barre d'état de 32 px (et sa seconde icône
/// d'actualisation) : l'information reste visible sans voler une ligne à la
/// grille, et il n'y a plus qu'un seul bouton d'actualisation (celui de l'AppBar).
class _EpgAppBarTitle extends StatelessWidget {
  const _EpgAppBarTitle({required this.loadedAt, required this.refreshing});

  final ValueListenable<DateTime?> loadedAt;
  final bool refreshing;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final style = Theme.of(context)
        .textTheme
        .labelLarge
        ?.copyWith(color: scheme.onSurfaceVariant);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            l.epgGuideTv,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: 16),
        Flexible(
          child: ValueListenableBuilder<DateTime?>(
            valueListenable: loadedAt,
            builder: (context, at, _) {
              final String? label;
              if (refreshing) {
                label = l.updating;
              } else if (at == null) {
                label = null;
              } else {
                final time = MaterialLocalizations.of(context)
                    .formatTimeOfDay(TimeOfDay.fromDateTime(at));
                label = '${l.homeRefreshDone} $time';
              }
              if (label == null) return const SizedBox.shrink();
              return Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style,
              );
            },
          ),
        ),
      ],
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
    return ValueListenableBuilder<String?>(
      valueListenable: controller.targetedChannel,
      builder: (context, channelName, _) {
        if (channelName == null) {
          // Aucune chaîne ciblée : rien ici. L'invite « Sélectionnez une
          // chaîne… » est déjà affichée par la mini-barre sous la frise ; la
          // répéter dans un second bandeau volait 40 px à la grille.
          return const SizedBox.shrink();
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
