// ignore_for_file: invalid_use_of_protected_member

part of 'player_screen.dart';

extension _PlayerEpisodeLogic on PlayerScreenState {
  void _onControllerUpdate() {
    if (!mounted) return;
    _syncImmersive();
    // Ré-applique la piste audio mémorisée une fois le flux initialisé (ne
    // bloque pas la lecture : la sélection est best-effort).
    final active = _controller;
    if (active != null && active.value.isInitialized && !_appliedAudioPref) {
      _appliedAudioPref = true;
      _applySavedAudioTrack(active);
      // Découverte des sous-titres intégrés : la liste des pistes texte arrive
      // par vagues, donc on la rejoue (voir [_startEmbeddedScan]).
      _startEmbeddedScan(active);
    }
    if (active != null &&
        _status == _PlayerStatus.ready &&
        widget.contentType != PlaybackContentType.live) {
      _checkpoint.observe(active.value);
      if (active.value.isInitialized && !active.value.hasError) {
        _resumePlaying = active.value.isPlaying;
      }
    }
    final playing = _controller?.value.isPlaying;
    if (playing != null && playing != _lastKnownPlaying) {
      _lastKnownPlaying = playing;
      if (playing) {
        // Prechauffage de la chaine suivante declenche ici, et non au lancement :
        // c'est le premier instant ou la lecture courante est reellement etablie.
        unawaited(_startPreload());
      }
      setState(() {});
    }
    if (_status != _PlayerStatus.ready) return;
    final controller = _controller;
    if (controller != null &&
        !controller.value.isCompleted &&
        _completionHandled) {
      _nextEpisodeTimer?.cancel();
      _nextEpisode = null;
      _completionHandled = false;
      if (mounted) setState(() {});
    }
    if (controller != null &&
        !controller.value.hasError &&
        controller.value.isCompleted &&
        !_completionHandled &&
        widget.contentType == PlaybackContentType.series) {
      _completionHandled = true;
      _markCurrentEpisodeWatched();
      _offerNextEpisode();
    }
    if (controller != null &&
        !controller.value.hasError &&
        controller.value.isCompleted &&
        !_completionHandled &&
        widget.contentType == PlaybackContentType.vod) {
      _completionHandled = true;
      _exitAfterMovieEnd();
    }
    if (controller == null || !controller.value.hasError) return;
    if (_status == _PlayerStatus.loading &&
        _proxySessions[controller]?.unsupportedDash == true) {
      return;
    }
    debugPrint('Orbit3D video error');
    _lastErrorDescription = controller.value.errorDescription;
    _handleActiveError();
  }

  /// Fin d'un film : retour à la page d'où la lecture a été lancée. Une feuille
  /// ou un dialogue resté ouvert (pistes audio, détails) est refermé d'abord,
  /// sinon la sortie ne fermerait que lui.
  void _exitAfterMovieEnd() {
    if (!mounted) return;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) {
      Navigator.of(context).popUntil((candidate) => candidate == route);
    }
    _requestExit();
  }

  /// Fin de lecture atteinte : l'épisode est « vu », même après une reprise
  /// (la position sauvegardée peut alors être périmée).
  void _markCurrentEpisodeWatched() {
    final series = widget.series;
    final episode = widget.episode;
    if (series == null || episode == null || widget.isLocalFile) return;
    unawaited(
      _watchedEpisodes.record(series, episode).catchError((Object _) {}),
    );
  }

  void _offerNextEpisode() {
    if (widget.isLocalFile) return;
    final series = widget.series;
    final episode = widget.episode;
    if (series == null || episode == null) return;
    final next = nextPlayableEpisode(series, episode);
    if (next == null) return;
    _nextEpisode = next;
    _nextEpisodeSeconds = 15;
    _nextEpisodeTimer?.cancel();
    if (widget.consecutiveEpisodes < 3) {
      _nextEpisodeTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (!mounted) {
          timer.cancel();
          return;
        }
        if (_nextEpisodeSeconds <= 1) {
          timer.cancel();
          _playNextEpisode(automatic: true);
        } else {
          setState(() => _nextEpisodeSeconds--);
        }
      });
    }
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _nextEpisode == next) _nextEpisodeFocus.requestFocus();
    });
  }

  Future<void> _playNextEpisode({bool automatic = false}) async {
    final next = _nextEpisode;
    final series = widget.series;
    if (next == null || series == null || !mounted) return;
    _nextEpisodeTimer?.cancel();
    _nextEpisode = null;
    final profileId = ref.read(currentProfileProvider)?.id ?? '';
    final disposal = _cleanup();
    final generation = _generation;
    try {
      await disposal.timeout(const Duration(seconds: 5));
      await _progressWriter.pending;
    } catch (error, stackTrace) {
      debugPrint(
        'Impossible de libérer le lecteur précédent : $error\n$stackTrace',
      );
      if (mounted && generation == _generation) {
        _lastErrorDescription = 'Impossible de libérer le lecteur précédent.';
        _setStatus(_PlayerStatus.error);
      }

      return;
    }
    if (!mounted ||
        generation != _generation ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    context.pushReplacement(
      '/player',
      extra: PlayerRouteData(
        streamUrl: next.streamUrl,
        title: next.title,
        progressId: PlaybackProgressService.idForProfile(
          profileId,
          'episode-${next.id}',
        ),
        contentType: PlaybackContentType.series,
        posterUrl: series.coverUrl,
        subtitle: series.genre,
        rating: series.rating > 0 ? series.rating : null,
        genre: series.genre.isNotEmpty ? series.genre : null,
        year: series.year,
        seriesName: series.title,
        episodeLabel: next.title,
        series: series,
        episode: next,
        consecutiveEpisodes: automatic ? widget.consecutiveEpisodes + 1 : 0,
      ),
    );
  }

  void _cancelNextEpisode() {
    _nextEpisodeTimer?.cancel();
    setState(() => _nextEpisode = null);
    if (_externalPlaybackLaunched) {
      _nextEpisodeFocus.requestFocus();
    } else {
      _focusNode.requestFocus();
    }
  }

  Episode? get _externalNextEpisode {
    final series = widget.series;
    final episode = widget.episode;
    if (widget.isLocalFile ||
        widget.contentType != PlaybackContentType.series ||
        series == null ||
        episode == null) {
      return null;
    }
    return nextPlayableEpisode(series, episode);
  }

  void _playExternalNextEpisode() {
    final next = _externalNextEpisode;
    if (next == null) return;
    _nextEpisode = next;
    unawaited(_playNextEpisode());
  }

  /// Ré-applique la piste audio choisie précédemment pour ce contenu
  /// (préférence mémorisée par contenu). Best-effort.
  /// Gère aussi les préférences au niveau série (langue forcée pour tous les épisodes).
  Future<void> _applySavedAudioTrack(VideoPlayerController controller) async {
    await applySavedAudioTrack(
      controller: controller,
      mediaKey: widget.progressId ?? widget.streamUrl,
      seriesId: widget.episode != null ? widget.series?.id : null,
      isCurrent: () => mounted && _controller == controller,
    );
  }

  /// Démarre le balayage des sous-titres intégrés du flux.
  ///
  /// Un contenu adaptatif publie ses pistes texte progressivement : la première
  /// sonde, juste après `isInitialized`, ne voit souvent qu'une partie de la
  /// liste (le manifeste) alors que les autres arrivent bien plus tard. On
  /// rejoue donc la sonde chaque seconde, en ne propageant
  /// que lorsque la liste change, jusqu'à un délai borné qui couvre le
  /// chargement observé.
  void _startEmbeddedScan(VideoPlayerController controller) {
    if (!kIsWeb && defaultTargetPlatform != TargetPlatform.android) return;
    final probeGeneration = _generation;
    final ctrl = ref.read(subtitleControllerProvider);
    _subtitlePreferences.startScan(ctrl);
    bool isCurrent() =>
        mounted && probeGeneration == _generation && _controller == controller;
    _embeddedScanner.start(
      player: controller,
      isCurrent: isCurrent,
      onTracks: (tracks, scanIsCurrent) async {
        ctrl.setEmbeddedContext(
          playerId: embeddedPlayerId(controller),
          tracks: tracks,
        );
        if (tracks.isNotEmpty) {
          LoggerService.instance.info(
            'sous-titres intégrés détectés: '
            '${tracks.map((t) => '${t.id}:${t.label}').join(', ')}',
          );
        }
        await _subtitlePreferences.applyAutomatic(
          controller: ctrl,
          tracks: tracks,
          contentType: widget.contentType,
          generation: probeGeneration,
          readForceNoSubtitles: () =>
              ref.read(advancedSettingsProvider).forceNoSubtitles,
          readMode: () => ref.read(advancedSettingsProvider).vodSubtitleMode,
          seriesId: widget.episode != null ? widget.series?.id : null,
          isCurrent: scanIsCurrent,
        );
      },
    );
  }
}
