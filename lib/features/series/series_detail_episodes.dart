part of 'series_detail_screen.dart';

/// Seuil au-delà duquel un épisode est considéré « vu » (80 % regardés),
/// tout en restant reprenable.
const double _autoWatchedThreshold = 0.8;

class _EpisodeCarousel extends StatefulWidget {
  const _EpisodeCarousel({
    super.key,
    required this.series,
    required this.episodes,
    required this.resume,
    this.initialFocusEpisodeId,
  });

  final Series series;
  final List<Episode> episodes;
  final bool resume;
  final String? initialFocusEpisodeId;

  @override
  State<_EpisodeCarousel> createState() => _EpisodeCarouselState();
}

class _EpisodeCarouselState extends State<_EpisodeCarousel> {
  int? _focusedIndex;
  late final ScrollController _scrollController;
  ({
    List<Episode> episodes,
    String seriesTitle,
    TextStyle seriesStyle,
    TextStyle episodeStyle,
    TextStyle statusStyle,
    TextScaler scaler,
    TextDirection direction,
    Locale? locale,
  })? _heightInputs;
  double _height = 0;

  @override
  void initState() {
    super.initState();
    final initialIndex = widget.episodes.indexWhere(
      (episode) => episode.id == widget.initialFocusEpisodeId,
    );
    _scrollController = ScrollController(
      initialScrollOffset: initialIndex > 0 ? initialIndex * 190 : 0,
    );
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  double _carouselHeight(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final l = AppLocalizations.of(context);
    final inherited = DefaultTextStyle.of(context).style;
    final inputs = (
      episodes: widget.episodes,
      seriesTitle: widget.series.title,
      seriesStyle: inherited.merge(theme.labelMedium),
      episodeStyle: inherited
          .merge(theme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
      statusStyle: inherited
          .merge(theme.labelSmall?.copyWith(fontWeight: FontWeight.w700)),
      scaler: MediaQuery.textScalerOf(context),
      direction: Directionality.of(context),
      locale: Localizations.maybeLocaleOf(context),
    );
    if (_heightInputs == inputs) return _height;

    double textHeight(String text, TextStyle style, int? maxLines) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: inputs.direction,
        textScaler: inputs.scaler,
        locale: inputs.locale,
        maxLines: maxLines,
        ellipsis: maxLines == null ? null : '…',
      )..layout(maxWidth: 190);
      final height = painter.height;
      painter.dispose();
      return height;
    }

    var titleHeight = 0.0;
    for (final episode in widget.episodes) {
      final title = _episodeTitleBelow(widget.series, episode);
      titleHeight = math.max(
        titleHeight,
        textHeight(title.isEmpty ? l.episode : title, inputs.episodeStyle, 3),
      );
    }
    _heightInputs = inputs;
    _height = 112 +
        8 +
        textHeight(inputs.seriesTitle, inputs.seriesStyle, 2) +
        3 +
        titleHeight +
        9 +
        4 +
        math.max(
          textHeight(l.resumeAction, inputs.statusStyle, null),
          textHeight(
            '${l.episodeWatched} · ${l.resumeAction}',
            inputs.statusStyle,
            null,
          ),
        ) +
        24 +
        8;
    return _height;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
          child: Text(
            _focusedIndex == null || _focusedIndex! >= widget.episodes.length
                ? l.episodesCount(widget.episodes.length)
                : '${_focusedIndex! + 1} / ${widget.episodes.length}',
            textAlign: TextAlign.end,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
          ),
        ),
        SizedBox(
          height: _carouselHeight(context),
          child: Stack(
            children: [
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _EpisodeOrbitPainter(scheme.primary),
                  ),
                ),
              ),
              DirectionalFocusBoundary(
                lockedAxis: Axis.horizontal,
                child: ListView.builder(
                  cacheExtent: 500,
                  controller: _scrollController,
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  itemCount: widget.episodes.length,
                  itemExtent: 190,
                  itemBuilder: (context, index) => _EpisodeTile(
                    key: ValueKey(
                      '${widget.resume ? 'resume' : 'season'}-episode-$index',
                    ),
                    series: widget.series,
                    episode: widget.episodes[index],
                    autofocus: widget.episodes[index].id ==
                        widget.initialFocusEpisodeId,
                    onFocus: () {
                      if (_focusedIndex != index) {
                        setState(() => _focusedIndex = index);
                      }
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _EpisodeOrbitPainter extends CustomPainter {
  const _EpisodeOrbitPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Rect.fromCenter(
      center: Offset(size.width / 2, 68),
      width: size.width * 1.05,
      height: 120,
    );
    canvas.drawOval(
      bounds,
      Paint()
        ..color = color.withValues(alpha: 0.28)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_EpisodeOrbitPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _ResetEpisodeDialog extends StatefulWidget {
  const _ResetEpisodeDialog({
    required this.title,
    required this.message,
    required this.resetLabel,
    this.markWatchedLabel,
  });

  final String title;
  final String message;
  final String resetLabel;

  /// Seconde action : forcer « vu » sans réinitialiser (épisode déjà entamé).
  final String? markWatchedLabel;

  @override
  State<_ResetEpisodeDialog> createState() => _ResetEpisodeDialogState();
}

enum _EpisodeAction { cancel, reset, markWatched }

class _ResetEpisodeDialogState extends State<_ResetEpisodeDialog> {
  final _cancelFocus = FocusNode();
  final _resetFocus = FocusNode();
  final _watchedFocus = FocusNode();
  late final Set<LogicalKeyboardKey> _openingKeys;

  @override
  void initState() {
    super.initState();
    _openingKeys = HardwareKeyboard.instance.logicalKeysPressed
        .where(_isSelectKey)
        .toSet();
  }

  static bool _isSelectKey(LogicalKeyboardKey key) =>
      key == LogicalKeyboardKey.select ||
      key == LogicalKeyboardKey.enter ||
      key == LogicalKeyboardKey.space ||
      key == LogicalKeyboardKey.gameButtonA;

  @override
  void dispose() {
    _cancelFocus.dispose();
    _resetFocus.dispose();
    _watchedFocus.dispose();
    super.dispose();
  }

  List<(FocusNode, _EpisodeAction)> get _buttons => [
        (_cancelFocus, _EpisodeAction.cancel),
        if (widget.markWatchedLabel != null)
          (_watchedFocus, _EpisodeAction.markWatched),
        (_resetFocus, _EpisodeAction.reset),
      ];

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (_openingKeys.contains(event.logicalKey)) {
      if (event is KeyUpEvent) _openingKeys.remove(event.logicalKey);
      return KeyEventResult.handled;
    }
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final ltr = Directionality.of(context) == TextDirection.ltr;
    final forward =
        ltr ? LogicalKeyboardKey.arrowRight : LogicalKeyboardKey.arrowLeft;
    final backward =
        ltr ? LogicalKeyboardKey.arrowLeft : LogicalKeyboardKey.arrowRight;
    final buttons = _buttons;
    final index = buttons.indexWhere((b) => b.$1.hasFocus);
    if (index < 0) return KeyEventResult.ignored;
    if (key == forward && index < buttons.length - 1) {
      buttons[index + 1].$1.requestFocus();
      return KeyEventResult.handled;
    }
    if (key == backward && index > 0) {
      buttons[index - 1].$1.requestFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.select ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.gameButtonA) {
      Navigator.of(context).pop(buttons[index].$2);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      canRequestFocus: false,
      onKeyEvent: _handleKey,
      child: AlertDialog(
        title: Text(widget.title),
        content: Text(widget.message),
        actions: [
          TextButton(
            autofocus: true,
            focusNode: _cancelFocus,
            onPressed: () => Navigator.of(context).pop(_EpisodeAction.cancel),
            child: Text(AppLocalizations.of(context).cancel),
          ),
          if (widget.markWatchedLabel != null)
            TextButton(
              focusNode: _watchedFocus,
              onPressed: () =>
                  Navigator.of(context).pop(_EpisodeAction.markWatched),
              child: Text(widget.markWatchedLabel!),
            ),
          TextButton(
            focusNode: _resetFocus,
            onPressed: () => Navigator.of(context).pop(_EpisodeAction.reset),
            child: Text(widget.resetLabel),
          ),
        ],
      ),
    );
  }
}


String _episodeCleanTitle(Series series, Episode episode) {
  var title = episode.title.trim();
  if (title.startsWith(series.title)) {
    title = title
        .substring(series.title.length)
        .replaceFirst(RegExp(r'^\s*[-–—]\s*'), '');
  }
  return title;
}

bool _episodeHasNumber(String title) =>
    RegExp(r'^S\d+E\d+([\s\-–—]|$)', caseSensitive: false).hasMatch(title);

String _episodeTitleBelow(Series series, Episode episode) {
  final title = _episodeCleanTitle(series, episode);
  return _episodeHasNumber(title)
      ? title
          .replaceFirst(
            RegExp(r'^S\d+E\d+\s*[-–—]?\s*', caseSensitive: false),
            '',
          )
          .trim()
      : title;
}

class _EpisodeTile extends ConsumerWidget {
  const _EpisodeTile({
    super.key,
    required this.series,
    required this.episode,
    required this.autofocus,
    required this.onFocus,
  });

  final Series series;
  final Episode episode;
  final bool autofocus;
  final VoidCallback onFocus;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final number = 'S${episode.season.toString().padLeft(2, '0')}'
        'E${episode.episodeNumber.toString().padLeft(2, '0')}';
    final episodeTitle = _episodeCleanTitle(series, episode);
    final hasNumber = _episodeHasNumber(episodeTitle);
    final label = episodeTitle.isNotEmpty
        ? (hasNumber ? episodeTitle : '$number — $episodeTitle')
        : '${l.episode} $number';
    final titleBelow = _episodeTitleBelow(series, episode);
    final canPlay = episode.streamUrl.isNotEmpty;
    final profileId = ref.watch(currentProfileProvider)?.id ?? '';
    final watched = ref.watch(watchedEpisodesProvider).containsKey(
          WatchedEpisodeEntry.keyFor(
            profileId: profileId,
            seriesId: series.id,
            season: episode.season,
            episodeNumber: episode.episodeNumber,
            episodeId: episode.id,
          ),
        );
    final progressId = PlaybackProgressService.idForProfile(
      profileId,
      'episode-${episode.id}',
    );
    final progress = ref.watch(playbackProgressServiceProvider).get(progressId);
    final progressFraction = progress?.fraction ?? 0;
    // Épisode auto-vu (>= 80 % regardés) : « Vu », mais toujours reprenable.
    final autoWatched = progress?.hasProgress == true &&
        progressFraction >= _autoWatchedThreshold;
    final isVu = watched || autoWatched;
    // En mode TV (pas de toucher), la coche n'apparaît que sur un épisode vu :
    // un cercle coché vide sur chaque tuile se lisait comme « déjà vu ».
    final showCheck = isVu || !ref.watch(tvModeProvider);
    // En cours : progression existante, sous le seuil de 80 %.
    final inProgress =
        progress?.hasProgress == true && progressFraction > 0 && !autoWatched;

    void onOpen() {
      if (!canPlay) return;
      context.push('/episode/detail', extra: (series, episode));
    }

    Future<void> setWatched(bool value, {bool clearProgress = false}) async {
      if (profileId.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l.episodeSelectProfile)),
        );
        return;
      }
      if (ref.read(currentProfileProvider)?.id != profileId) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l.episodeProfileChanged)),
        );
        return;
      }
      try {
        final watchedNotifier = ref.read(watchedEpisodesProvider.notifier);
        final progressService = ref.read(playbackProgressServiceProvider);
        if (value) {
          await watchedNotifier.record(series, episode);
          if (clearProgress && progress?.hasProgress == true) {
            await progressService.clear(progressId);
          }
        } else {
          if (watched) {
            await watchedNotifier.toggle(series, episode);
          }
          if (progress?.hasProgress == true) {
            await progressService.clear(progressId);
          }
        }
      } catch (_) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(l.episodeStatusFailed)),
          );
        }
      }
    }

    Future<void> onLongPress() async {
      final hasProgress = progress?.hasProgress == true;
      final canForceWatched = isVu && inProgress;
      final action = await showDialog<_EpisodeAction>(
        context: context,
        builder: (_) => _ResetEpisodeDialog(
          title: isVu ? l.episodeResetQuestion : l.episodeMarkWatchedQuestion,
          message: isVu && hasProgress
              ? l.episodeResetProgressMessage(label)
              : isVu
                  ? l.episodeMarkUnwatchedMessage(label)
                  : l.episodeMarkWatchedMessage(label),
          resetLabel: isVu ? l.reset : l.episodeMarkWatched,
          markWatchedLabel: canForceWatched ? l.episodeMarkWatched : null,
        ),
      );

      if (action == null || action == _EpisodeAction.cancel) return;
      if (!context.mounted) return;
      if (action == _EpisodeAction.markWatched) {
        await setWatched(true, clearProgress: true);
        return;
      }
      await setWatched(!isVu);
    }

    return Semantics(
      container: true,
      label:
          '${series.title}, $label${isVu ? ', ${l.episodeWatched}' : ''}${inProgress ? ', ${l.resumeAction}' : ''}',
      child: GestureDetector(
        onTap: canPlay ? onOpen : null,
        onLongPress: onLongPress,
        child: Column(
          children: [
            TvFocus(
              circular: true,
              autofocus: autofocus,
              onActivate: onOpen,
              onLongPress: onLongPress,
              onFocusChange: (focused) {
                if (!focused) return;
                onFocus();
                Scrollable.ensureVisible(
                  context,
                  alignment: 0.4,
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOut,
                );
              },
              child: Container(
                width: 112,
                height: 112,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      scheme.primaryContainer,
                      scheme.surfaceContainerHighest,
                    ],
                  ),
                  border: Border.all(
                    color: isVu
                        ? _watchedGreen
                        : scheme.primary.withValues(alpha: 0.6),
                    width: 2,
                  ),
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    if (series.coverUrl.isNotEmpty)
                      Positioned.fill(
                        child: ClipOval(
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              OrbitCachedImage(
                                imageUrl: series.coverUrl,
                                fit: BoxFit.cover,
                                placeholder: (_, __) => const SizedBox.shrink(),
                                errorWidget: (_, __, ___) =>
                                    const SizedBox.shrink(),
                              ),
                              ColoredBox(
                                color: Colors.black.withValues(alpha: 0.6),
                              ),
                            ],
                          ),
                        ),
                      ),
                    Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          canPlay
                              ? Icons.play_circle_outline
                              : Icons.play_circle,
                          color: series.coverUrl.isNotEmpty
                              ? Colors.white
                              : canPlay
                                  ? scheme.primary
                                  : scheme.outline,
                          size: 30,
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              number,
                              style: Theme.of(context)
                                  .textTheme
                                  .titleSmall
                                  ?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    color: series.coverUrl.isNotEmpty
                                        ? Colors.white
                                        : null,
                                  ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (showCheck)
                      Positioned(
                        right: 0,
                        bottom: 0,
                        child: ExcludeFocus(
                          child: GestureDetector(
                            onLongPress: onLongPress,
                            child: TooltipTheme(
                              data: const TooltipThemeData(
                                triggerMode: TooltipTriggerMode.manual,
                              ),
                              child: IconButton(
                                tooltip: isVu
                                    ? l.episodeMarkUnwatched
                                    : l.episodeMarkWatched,
                                onPressed: () => setWatched(!isVu),
                                icon: Icon(
                                  isVu
                                      ? Icons.check_circle
                                      : Icons.check_circle_outline,
                                  color: isVu
                                      ? _watchedGreen
                                      : series.coverUrl.isNotEmpty
                                          ? Colors.white
                                          : scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Tooltip(
              message: series.title,
              child: Text(
                series.title,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
              ),
            ),
            const SizedBox(height: 3),
            Tooltip(
              message: label,
              child: Text(
                titleBelow.isEmpty
                    ? AppLocalizations.of(context).episode
                    : titleBelow,
                textAlign: TextAlign.center,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: isVu ? scheme.onSurfaceVariant : null,
                    ),
              ),
            ),
            if (inProgress && progress != null && progress.durationMs > 0)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: LinearProgressIndicator(
                    value: progress.fraction,
                    minHeight: 3,
                    backgroundColor:
                        scheme.onSurfaceVariant.withValues(alpha: 0.15),
                  ),
                ),
              ),
            if (inProgress || isVu)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  inProgress && isVu
                      ? '${l.episodeWatched} · ${l.resumeAction}'
                      : inProgress
                          ? l.resumeAction
                          : l.episodeWatched,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: inProgress ? scheme.primary : _watchedGreen,
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
