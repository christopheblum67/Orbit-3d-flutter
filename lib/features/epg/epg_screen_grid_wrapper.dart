part of 'epg_screen.dart';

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
