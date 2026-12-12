// ignore_for_file: invalid_use_of_protected_member

part of 'player_screen.dart';

extension _PlayerRecoveryLogic on PlayerScreenState {
  Future<void> _handleActiveError() async {
    if (!mounted || _handlingError) return;
    final gen = _generation;
    _handlingError = true;
    _saveProgress(preserveOnError: true);
    final failingController = _controller;
    _controller = null;
    failingController?.removeListener(_onControllerUpdate);
    if (!mounted || gen != _generation) {
      _handlingError = false;
      return;
    }
    // `_controller` est maintenant null mais `_status` vaut encore `ready` :
    // le build construit `ReadyPlayer(controller: player!)` et n'importe quel
    // rebuild (auto-masquage du footer ~5 s après un tap, listener du lecteur)
    // crashe sur le null-check tant que la reprise n'a pas abouti. On force
    // l'affichage « chargement » dès ici ; `_startAttempt` (ou `_setStatus`
    // error) prendra le relais ensuite.
    if (mounted) _setStatus(_PlayerStatus.loading);
    // Let the platform error callback finish before cancelling its event stream.
    await Future<void>.delayed(Duration.zero);
    if (failingController != null) {
      final disposal = await safeAsync(
        () => _disposeController(failingController)
            .timeout(const Duration(seconds: 5)),
        context: 'PlayerScreen.disposeAfterError',
      );
      if (disposal.isFailure) {
        await _progressWriter.pending;
        if (mounted && gen == _generation) {
          _handlingError = false;
          _setStatus(_PlayerStatus.error);
        }
        return;
      }
    }
    await _progressWriter.pending;
    if (!mounted || gen != _generation) return;
    final errorDesc = _lastErrorDescription;
    final host = Uri.tryParse(_activeStreamUrl)?.host ?? '';
    final isProviderBlockError = PlayerScreenState.isProviderBlock(errorDesc);

    // Enregistre l'échec dans le circuit breaker si c'est un blocage fournisseur
    if (isProviderBlockError && host.isNotEmpty) {
      ref.read(hostCircuitBreakerProvider).recordFailure(host);
    }

    final recovery = playbackRecoveryAction(
      description: errorDesc,
      attempts: _autoRecoveryAttempts,
    );
    if (recovery == PlaybackRecoveryAction.showError) {
      _handlingError = false;
      _setStatus(_PlayerStatus.error);
      return;
    }

    if (recovery == PlaybackRecoveryAction.retry) {
      _autoRecoveryAttempts++;
      if (isPlaybackDecoderError(errorDesc)) {
        _decoderModeOverride = decoderRecoveryMode(
              errorDesc,
              VideoDecoderPrefs.mode,
            ) ??
            _decoderModeOverride;
      }
      _handlingError = false;
      if (!mounted || gen != _generation) return;
      _startAttempt();
      return;
    }
    _handlingError = false;
    _setStatus(_PlayerStatus.error);
    if (_engineConfig.fallback.isExternal) {
      final launched = await _launchFallbackExternal();
      if (launched && mounted && gen == _generation) {
        _showExternalPlaybackState();
      }
    }
  }

  void _goNext({bool focusControls = true}) {
    if (!_hasNext) return;
    _showFooterBar(focusControls: focusControls);
    // `_switchTo` incremente `_generation` de facon synchrone avant son
    // premier `await`, donc un zapping rapide reste correctement ordonne :
    // chaque appel voit l'_index deja change et les appels obsoletes sont
    // abandonnes par la garde de generation.
    unawaited(_switchTo(_index + 1));
  }

  void _goPrevious({bool focusControls = true}) {
    if (!_hasPrevious) return;
    _showFooterBar(focusControls: focusControls);
    unawaited(_switchTo(_index - 1));
  }

  /// Déplace la lecture de [delta] (boutons retour 10s / avance 30s).
  void _seekBy(Duration delta) {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    var position = controller.value.position + delta;
    if (position < Duration.zero) position = Duration.zero;
    final duration = controller.value.duration;
    if (duration > Duration.zero && position > duration) {
      position = duration;
    }
    controller.seekTo(position);
    _showFooterBar();
  }

  /// Bascule sur [target].
  ///
  /// Asynchrone a dessein : `pause()` est une commande plateforme. Sans
  /// `await`, l'ancien lecteur restait branche quelques centaines de ms apres
  /// que le nouveau eut commence, ce qui suffisait a faire cohabiter deux
  /// decodeurs audio sur la meme chaine. Le zapping etant pilote par une
  /// succession d'appuis sur `_goNext`/`_goPrevious`, chaque appel incremente
  /// `_generation` : une bascule annulee entre-temps est abandonnee sans
  /// toucher au controleur, qui reste la propriete du lecteur en cours.
  Future<void> _switchTo(int target) async {
    if (!mounted ||
        target == _index ||
        target < 0 ||
        target >= _channels.length) {
      LoggerService.instance.info(
        'ZAPPING_ABORT _switchTo: target=$target index=$_index channels=${_channels.length} mounted=$mounted',
      );
      return;
    }
    final gen = ++_generation;
    _autoRecoveryAttempts = 0;
    _externalPlaybackLaunched = false;
    _greenScreenDetected = false;
    _decoderModeOverride = null;
    _checkpoint.reset();
    _resumePlaying = true;
    _handlingError = false;
    // Nouveau contenu (zapping) : la piste externe du flux précédent ne doit
    // pas continuer de s'afficher. Le contrôleur est partagé et le player
    // (re)joue le même média sur `_retry` : le reset n'a lieu qu'ici, au vrai
    // changement de contenu.
    ref.read(subtitleControllerProvider).resetForNewContent();
    final forward = target > _index;
    final oldActive = _controller;
    final newActive = _takeCachedFor(target);
    if (forward) {
      _adjacentPlayers.clearPrevious();
    } else {
      _adjacentPlayers.clearNext();
    }
    _index = target;
    _preloader.cancel();
    _controller = newActive;
    _lastKnownPlaying = null;
    _appliedAudioPref = false;
    if (oldActive != null) {
      oldActive.removeListener(_onControllerUpdate);
      if (oldActive.value.isInitialized &&
          !oldActive.value.hasError &&
          !PlayerCrashGuard.safeMode &&
          !ref.read(tvModeNotifierProvider).enabled) {
        // `await` avant toute decision : tant que la commande plateforme n'est
        // pas passee, l'ancien decodeur audio tourne encore.
        final precedingPause = _pendingZapPause;
        final pause = () async {
          if (precedingPause != null) await precedingPause;
          await oldActive.pause();
        }();
        _pendingZapPause = pause;
        try {
          await pause;
        } finally {
          if (identical(_pendingZapPause, pause)) _pendingZapPause = null;
        }
        if (!mounted || gen != _generation) {
          LoggerService.instance.info(
            'ZAPPING_ABORT _switchTo (pause old): gen=$gen cur=$_generation',
          );
          // Un autre zapping a pris la main pendant l'attente : cet ancien
          // controleur n'appartient plus a personne. On ne le remet surtout
          // pas en cache, on le libere.
          _disposeController(oldActive);
          return;
        }
        if (forward) {
          _adjacentPlayers.setPrevious(target - 1, oldActive);
        } else {
          _adjacentPlayers.setNext(target + 1, oldActive);
        }
      } else {
        oldActive.dispose();
      }
    }
    final pendingPause = _pendingZapPause;
    if (pendingPause != null) await pendingPause;
    if (!mounted || gen != _generation) return;
    if (newActive != null) {
      newActive.addListener(_onControllerUpdate);
      // Le focus audio est pris ICI, apres la pause confirmee de l'ancien
      // lecteur : c'est cet ordre qui supprime le recouvrement, pas le flag.
      newActive.play();
      _setStatus(_PlayerStatus.ready);
      // Réattache la détection de stall au NOUVEAU contrôleur : avant ce
      // rappel, elle continuait de surveiller l'ancien (mis en pause ou
      // disposé par _switchTo) — la détection morte l'heure suivante, ou un
      // tick sur un contrôleur disposé si l'ancien était en erreur.
      _startStallDetection();
      _showInfoBrief();
      LoggerService.instance.info(
        'ZAPPING_SWITCH_DONE target=$_index (cached controller)',
      );
    } else {
      LoggerService.instance.info(
        'ZAPPING_SWITCH_COLD target=$_index -> _startAttempt',
      );
      _startAttempt();
    }
    _startPreload();
  }

  VideoPlayerController? _takeCachedFor(int target) {
    final cached = _adjacentPlayers.take(target);
    if (cached == null) return null;
    cached.removeListener(_onControllerUpdate);
    if (!cached.value.isInitialized || cached.value.hasError) {
      cached.dispose();
      return null;
    }
    return cached;
  }

  Future<void> _startPreload() async {
    if (widget.isLocalFile) return;
    LoggerService.instance.info('ZAPPING_PRELOAD start');
    final gen = _generation;
    if (!mounted || _channels.isEmpty) return;
    if (!ref.read(advancedSettingsProvider).zeroLagPrefetch) return;
    // Sur TV ou en mode sûr, éviter un second lecteur et son décodeur.
    if (ref.read(tvModeNotifierProvider).enabled || PlayerCrashGuard.safeMode) {
      return;
    }
    // Ne pas precharger pendant que la lecture courante se bat encore : le
    // panneau limite les connexions simultanees et un prechargement en echec
    // aggrave les 401 de la chaine en cours.
    // Precharger uniquement quand la lecture courante est CONFIRMEE en cours.
    // Sinon (controleur absent, pas encore initialise, ou fige) le
    // prechargement consomme le budget de connexions du panneau et affame le
    // flux en cours : on observait 4 x 401 en cascade toutes les 4 s pendant
    // que la position du flux principal restait bloquee.
    final current = _controller;
    final candidate = preloadCandidate(
      channels: _channels,
      currentIndex: _index,
      hasCachedNext: _adjacentPlayers.hasNext,
      pendingIndex: _preloader.pendingIndex,
      currentInitialized: current?.value.isInitialized ?? false,
      currentPlaying: current?.value.isPlaying ?? false,
    );
    if (candidate == null) return;
    if (_requiresProtectedProxy(candidate.url)) return;
    final target = candidate.index;
    // Préchargement relais uniquement si le proxy est prêt.
    final targetUrl = _relayForPlayback(
      candidate.url,
      proxyReady: ref.read(rustProxyManagerProvider).isReady,
    );
    await _preloader.start(
      index: target,
      attempts: _userAgentOrder(),
      isCurrent: () =>
          mounted &&
          gen == _generation &&
          !_requiresProtectedProxy(candidate.url),
      create: (attempt) => VideoPlayerController.networkUrl(
        Uri.parse(targetUrl),
        httpHeaders: _resolvedHeaders(targetUrl, attempt),
        videoPlayerOptions: _exclusivePlayback,
      ),
      initialize: (controller) async {
        final result = await safeAsync(
          () => controller.initialize().timeout(_probTimeout),
          context: '_startPreload controller.initialize',
        );
        if (result.isFailure) {
          debugPrint('Orbit3D preload error: ${result.errorOrNull}');
        }
        return !result.isFailure;
      },
      isUsable: (controller) => !controller.value.hasError,
      pause: (controller) => unawaited(controller.pause()),
      canAccept: () => !_adjacentPlayers.hasNext,
      accept: _adjacentPlayers.setNext,
      dispose: (controller) => unawaited(_disposeController(controller)),
    );
  }

  Future<void> _disposeController(VideoPlayerController controller) async {
    // Coupe le pont sous-titres intégrés de CE lecteur avant de libérer la
    // texture : le polling s'arrête et l'état est vidé sans toucher à un
    // éventuel autre lecteur (préchauffage).
    _subtitleController.detachEmbedded(embeddedPlayerId(controller));
    // Arrête le balayage s'il visait CE lecteur (le timer se neutralise sinon
    // au tick suivant, mais autant le libérer tout de suite).
    _embeddedScanner.stopPlayer(controller);
    controller.removeListener(_onControllerUpdate);
    final session = _proxySessions.remove(controller);
    try {
      await controller.dispose();
    } finally {
      session?.close();
    }
  }

  Future<void> _disposeActive() {
    final controller = _controller;
    _controller = null;
    if (controller == null) return Future<void>.value();
    return _disposeController(controller);
  }

  void _setStatus(_PlayerStatus status) {
    if (!mounted) return;
    final wasReady = _status == _PlayerStatus.ready;
    setState(() {
      _status = status;
    });
    _syncImmersive();

    // Démarre/arrête la détection de stall selon le statut
    if (status == _PlayerStatus.ready && !wasReady) {
      _startStallDetection();
    } else if (wasReady && status != _PlayerStatus.ready) {
      _stopStallDetection();
    }
  }

  void _startStallDetection() {
    final controller = _controller;
    if (controller != null && controller.value.isInitialized) {
      final detector = ref.read(stallDetectorProvider);
      final watched = VideoPlayerWatchable(controller);
      // Ne redémarre pas un détecteur déjà attaché au MÊME contrôleur : les
      // transitions ready->ready (zapping sur cache) relancent plusieurs fois
      // la détection dans la même frame, on économise le restart inutile.
      if (detector.isRunning && detector.isAttachedTo(watched)) {
        return;
      }
      _stallDetector = detector;
      detector.start(watched);
    }
  }

  void _stopStallDetection() {
    _stallDetector?.stop();
    _stallDetector = null;
  }

  /// Relance explicitement la lecture après l'action de l'utilisateur.
  Future<void> _retry() async {
    final now = DateTime.now();
    if (_retrying ||
        (_lastRetryTime != null &&
            now.difference(_lastRetryTime!) < const Duration(seconds: 2))) {
      return; // debounce : une relance au plus toutes les 2 s
    }
    _lastRetryTime = now;
    _retrying = true;
    if (mounted) setState(() {});

    try {
      _generation++;
      _preloader.cancel();
      _handlingError = false;
      _autoRecoveryAttempts = 0;
      _externalPlaybackLaunched = false;
      _externalSession = null;
      _externalCompleted = false;
      _nextEpisodeTimer?.cancel();
      _nextEpisode = null;
      _greenScreenDetected = false;
      _adjacentPlayers.clear();
      _disposeActive();
      _setStatus(_PlayerStatus.loading);

      _startAttempt();
      _startPreload();
    } finally {
      _retrying = false;
      if (mounted) setState(() {});
    }
  }
}
