// ignore_for_file: invalid_use_of_protected_member

part of 'player_screen.dart';

extension _PlayerStartLogic on PlayerScreenState {
  void _initializePlayer() {
    _generation++;
    _handlingError = false;
    _autoRecoveryAttempts = 0;
    _externalPlaybackLaunched = false;
    _externalSession = null;
    _externalCompleted = false;
    _nextEpisodeTimer?.cancel();
    _nextEpisode = null;
    _greenScreenDetected = false;
    _lastErrorDescription = null;
    _startAttempt();
    _startPreload();
  }

  /// Attend que le moniteur de connectivite confirme le reseau, sans bloquer
  /// plus de [budget]. Evite de condamner la lecture sur un etat `none` encore
  /// en cours de resolution au demarrage de l'ecran.
  Future<void> _waitForOnline(Duration budget) async {
    final connectivity = ref.read(connectivityMonitorProvider);
    final deadline = DateTime.now().add(budget);
    while (DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      if (!mounted) return;
      if (connectivity.isOnline) {
        debugPrint('📶 Network confirmed after ${budget.inSeconds}s budget.');
        return;
      }
    }
  }

  Future<void> _startAttempt() async {
    final gen = _generation;
    if (!mounted) return;
    _protectedPlaybackUnsupported = false;
    if (_lastErrorDescription == protectedPlaybackUnsupported) {
      _lastErrorDescription = null;
    }

    // Refroidissement après un 401 anti-leech : on laisse l'endpoint avant de
    // repartir, sinon on accumulate les refus et le blocage s'allonge.
    if (!widget.isLocalFile) await _rateLimit.wait();
    if (!mounted || gen != _generation) return;

    // Connectivite au demarrage. ConnectivityMonitor demarre a
    // ConnectivityResult.none et resout son etat initial de facon asynchrone :
    // un refus immediat affichait "flux indisponible" alors que le reseau
    // revenait quelques dizaines de millisecondes plus tard, sans qu'aucune
    // reprise ne soit declenchee. On patiente donc brievement avant d'echouer.
    final connectivity = ref.read(connectivityMonitorProvider);
    if (!widget.isLocalFile && !connectivity.isOnline) {
      debugPrint('📶 Network not confirmed yet, waiting before failing...');
      await _waitForOnline(const Duration(seconds: 6));
    }
    if (!mounted || gen != _generation) return;
    if (!widget.isLocalFile && !connectivity.isOnline) {
      debugPrint('📶 Still offline after grace period.');
      if (gen == _generation) _setStatus(_PlayerStatus.error);
      return;
    }

    // Applique la config « Night Focus » au processeur audio natif AVANT la
    // création d'un contrôleur, pour qu'elle soit active à la configuration
    // du pipeline audio (par défaut : by-pass quand le switch maître est OFF).
    final nf = ref.read(advancedSettingsProvider);
    await NightFocusAudioService.push(
      nf.nightFocusEnabled,
      dialogueBoostDb: nf.nightFocusDialogueBoost ? 4.0 : 0,
      bassKillerCutoffHz: nf.nightFocusBassKiller ? 120.0 : 0,
      vocalGainDb: nf.nightFocusDialogueBoost ? nf.nightFocusVocalGainDb : 0,
      audioDelayMs: nf.nightFocusAudioShiftMs,
      volumeNormalization: nf.nightFocusVolumeNormalization,
    );
    // Applique la configuration de lecture par profil (tampon media3 + limite
    // de résolution) AVANT la création du contrôleur ExoPlayer.
    await PlayerProfileService.push(
      Media3PlaybackProfile.forProfile(
        ref.read(deviceProfileProvider),
        live: widget.contentType == PlaybackContentType.live,
      ),
      decoderModeOverride: _decoderModeOverride,
    );
    if (!mounted || gen != _generation) return;
    if (!widget.isLocalFile && !isLikelyStreamUrl(_activeStreamUrl)) {
      if (gen == _generation) _setStatus(_PlayerStatus.error);
      return;
    }
    final subscription =
        widget.isLocalFile ? null : ref.read(activeSubscriptionProvider);
    if (subscription?.type == SubscriptionType.xtream) {
      await preparePlayerCloudflare(
        session: ref.read(cloudflareSessionProvider),
        isLocalFile: false,
        isXtream: true,
        panelUrl: subscription?.baseUrl,
      );
    }
    if (!mounted || gen != _generation) return;
    // Flux préchauffé par la grille Live TV : zapping sans démarrage à froid.
    final prewarmed = !widget.isLocalFile &&
            (widget.headers == null || widget.headers!.isEmpty) &&
            widget.contentType == PlaybackContentType.live &&
            _autoRecoveryAttempts == 0 &&
            !_requiresProtectedProxy(_activeStreamUrl)
        ? StreamPrewarmService.instance.take(_activeStreamUrl)
        : null;
    if (prewarmed != null) {
      // Force l'arrêt de l'ancien contrôleur AVANT d'assigner le nouveau
      // pour éviter le chevauchement audio (doublage).
      if (_controller != null && _controller!.value.isPlaying) {
        await _controller!.pause();
      }
      _disposeActive();
      _controller = prewarmed;
      prewarmed.addListener(_onControllerUpdate);
      _appliedAudioPref = false;
      // Configurer l'audio AVANT de jouer
      await _applySavedAudioTrack(prewarmed);
      prewarmed.play();
      if (!mounted || gen != _generation || _controller != prewarmed) {
        _disposeController(prewarmed);
        return;
      }
      _setStatus(_PlayerStatus.ready);
      _showInfoBrief();
      unawaited(_recordHistory());
      return;
    }
    _setStatus(_PlayerStatus.loading);
    // Si le moteur principal du type de contenu est une application externe
    // (VLC / MX), on tente d'abord de diriger la lecture vers celle-ci.
    if (_engineConfig.primary.isExternal) {
      final external = await _launchExternal();
      if (!mounted || gen != _generation) return;
      if (external) {
        _showExternalPlaybackState();
        return;
      }
      // Échec du lecteur externe : on retombe sur le moteur interne.
    }
    // Priorité : sur les serveurs hybrides, l'URL « style live » /u/p/{id}
    // (redirigée vers un CDN signé) fonctionne pour le VOD tandis que le
    // chemin /movie/{id} renvoie 401. On tente donc les variantes dans
    // l'ordre, en complétant par les User-Agents si toutes échouent.
    final variants = await _resolvedVariants();
    _decoderInitializationError = false;
    var rateLimitedAttempts = 0;
    for (final attemptUrl in variants) {
      final found = await _tryPlay(gen, attemptUrl);
      if (found) return;
      if (!mounted || gen != _generation) return;
      if (_decoderInitializationError) {
        await _handleActiveError();
        return;
      }
      if (_rateLimit.lastAttemptLimited) {
        rateLimitedAttempts++;
        // Un refus isolé reste toléré : sur les serveurs hybrides, le chemin
        // /movie/{id} renvoie 401 alors que /u/p/{id} fonctionne, et l'ordre
        // des variantes n'est pas garanti. Au-delà de
        // [_maxRateLimitedVariants] refus, le blocage est celui du serveur :
        // continuer n'y achetera qu'un refus de plus, chaque variante
        // repayant au passage toute la séquence de backoff native.
        if (rateLimitedAttempts >= _maxRateLimitedVariants) break;
      }
    }
    if (gen == _generation) {
      if (_protectedPlaybackUnsupported) {
        _lastErrorDescription = protectedPlaybackUnsupported;
        _setStatus(_PlayerStatus.error);
        return;
      }
      // Échec du moteur interne : si le moteur de secours est externe, on
      // bascule sur le fallback (ex. libVLC) avant de déclarer une erreur.
      if (_engineConfig.fallback.isExternal) {
        final external = await _launchFallbackExternal();
        if (!mounted || gen != _generation) return;
        if (external) {
          _showExternalPlaybackState();
          return;
        }
      }
      _setStatus(_PlayerStatus.error);
    }
  }

  /// Tente de diriger la lecture vers le moteur de secours externe (fallback,
  /// ex. libVLC) en cas d'échec du moteur principal interne.
  Future<bool> _launchFallbackExternal() async {
    final engine = _engineConfig.fallback;
    return _launchConfiguredExternal(engine);
  }

  Future<void> _openProviderWebsite() async {
    final uri = providerVerificationUri(
      ref.read(activeSubscriptionProvider)?.baseUrl,
    );
    if (uri == null) {
      _showProviderWebsiteError();
      return;
    }

    final l = AppLocalizations.of(context);
    await showDialog<void>(
      context: context,
      useSafeArea: false,
      builder: (_) => Dialog.fullscreen(
        child: ProviderVerificationDialog(
          uri: uri,
          title: l.openProviderWebsite,
          instructions: l.cloudflareChallengeHelp,
          closeLabel: l.close,
        ),
      ),
    );
  }

  void _showProviderWebsiteError() {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(AppLocalizations.of(context).providerWebsiteUnavailable),
      ),
    );
  }

  /// Privilégie automatiquement l'agent navigateur avant les alternatives.
  List<int> _userAgentOrder() {
    return playbackUserAgentOrder(
      tlsImpersonation: true,
    );
  }

  String _relayForPlayback(String url, {required bool proxyReady}) {
    if (!proxyReady) return url;
    if (_requiresProtectedProxy(url)) return url;
    return maybeRebaseThroughProxy(url, proxyReady: true);
  }

  bool _requiresProtectedProxy(String url) {
    if (widget.isLocalFile) return false;
    if (widget.headers?.isNotEmpty == true) return true;
    return needsProtectedPlaybackProxy(
      isLocalFile: false,
      suppliedHeaders: widget.headers,
      sessionHeaders: playerCloudflareHeaders(
        session: ref.read(cloudflareSessionProvider),
        isLocalFile: false,
        panelUrl: ref.read(activeSubscriptionProvider)?.baseUrl,
        playbackUrl: url,
      ),
    );
  }

  /// Variantes d'URL candidates à tenter. Quand le proxy Rust est prêt et
  /// que le flux est un candidat (draap.online), chaque variante est rebasée
  /// via le relais local : l'entrée passe par `/proxy/hls` (manifest HLS/DASH)
  /// ou `/proxy/stream|segment` (média), puis le player suit les URLs
  /// réécrites `/hls/<hash>/…` renvoyées par le serveur. Comportement
  /// inchangé si le proxy n'est pas prêt ou si l'URL n'est pas relayable.
  Future<List<String>> _resolvedVariants() async {
    if (widget.isLocalFile) return [_activeStreamUrl];
    final manager = ref.read(rustProxyManagerProvider);
    // Démarrage best-effort (no-op si binaire absent / Android sans hook FFI),
    // borné par le ping : on attend une fenêtre courte AVANT de relayer.
    if (isRelayCandidate(_activeStreamUrl) && !manager.isReady) {
      await manager.ensureStarted();
    }
    var variants = streamUrlVariants(_activeStreamUrl);
    if (manager.isReady) {
      variants =
          variants.map((u) => _relayForPlayback(u, proxyReady: true)).toList();
    }
    return variants;
  }

  /// Construit les en-têtes HTTP standards du lecteur pour une URL de flux.
  Map<String, String> _resolvedHeaders(String url, int agentIndex) {
    // Get panel URL from active subscription for Xtream Referer
    final activeSub = ref.read(activeSubscriptionProvider);
    final panelUrl = activeSub?.baseUrl;
    final safePanelUrl = providerVerificationUri(panelUrl)?.origin;

    final base =
        streamHeaders(url, userAgentIndex: agentIndex, panelUrl: safePanelUrl);

    base.addAll(
      playerCloudflareHeaders(
        session: ref.read(cloudflareSessionProvider),
        isLocalFile: widget.isLocalFile,
        panelUrl: panelUrl,
        playbackUrl: url,
      ),
    );
    if (widget.headers != null) base.addAll(widget.headers!);
    return base;
  }

  /// Configuration de moteur du type de contenu couramment lu.
  PlayerPerTypeConfig get _engineConfig =>
      ref.read(advancedSettingsProvider).configFor(widget.contentType);

  /// Tente de diriger la lecture vers une application externe (VLC / MX).
  /// Renvoie `true` si le lancement a réussi (le player interne se met en
  /// pause et l'utilisateur poursuit dans l'app externe).
  Future<bool> _launchExternal() async {
    final engine = _engineConfig.primary;
    return _launchConfiguredExternal(engine);
  }

  Future<bool> _launchConfiguredExternal(PlayerEngine engine) async {
    final session = newExternalPlaybackSession();
    _externalSession = session;
    _externalCompleted = false;
    final launched = await launchExternalPlayback(
      engine: engine,
      url: _activeStreamUrl,
      session: session,
      positionMs: widget.contentType == PlaybackContentType.live
          ? null
          : _checkpoint.position.inMilliseconds,
    );
    if (!launched && _externalSession == session) _externalSession = null;
    return launched;
  }

  void _showExternalPlaybackState() {
    _externalPlaybackLaunched = true;
    _setStatus(_PlayerStatus.error);
    unawaited(_recordHistory());
    if (_externalCompleted) _offerNextEpisode();
  }

  void _onGreenScreenDetected() {
    if (!mounted || _status != _PlayerStatus.ready || _greenScreenDetected) {
      return;
    }

    _greenScreenDetected = true;
    _saveProgress(preserveOnError: true);
    final controller = _controller;
    _controller = null;
    _setStatus(_PlayerStatus.error);
    if (controller != null) unawaited(_disposeController(controller));
  }

  Future<bool> _tryPlay(int gen, String url) async {
    // Chaque tentative repart d'un état de refus neutre : le drapeau est
    // réarmé par le limiteur si, et seulement si, ce nouvel essai
    // est lui aussi refusé.
    _rateLimit.startAttempt();
    final circuitBreaker = ref.read(hostCircuitBreakerProvider);
    final host = Uri.tryParse(url)?.host ?? '';

    // Vérifier le circuit breaker avant de tenter
    if (host.isNotEmpty && circuitBreaker.isInCooldown(host)) {
      final remaining = circuitBreaker.remainingCooldown(host);
      debugPrint(
        'HostCircuitBreaker: $host in cooldown, ${remaining.inSeconds}s remaining',
      );
      if (gen == _generation) {
        _setStatus(_PlayerStatus.error);
      }
      return false;
    }

    final userAgentOrder = widget.isLocalFile ? <int>[0] : _userAgentOrder();
    // La config media3 est lue à la CONSTRUCTION de l'ExoPlayer : ce `push`
    // garantit que la relance applique bien le profil de l'appareil, même
    // appelée depuis un chemin qui n'a pas déjà poussé (_startAttempt, prewarm).
    // Sans effet si le profil est inchangé (dedup dans PlayerProfileService).
    await PlayerProfileService.pushForDevice(
      ref.read(deviceProfileProvider),
      decoderModeOverride: _decoderModeOverride,
      live: widget.contentType == PlaybackContentType.live,
    );
    if (!mounted || gen != _generation) return false;
    for (final agentIndex in userAgentOrder) {
      // Laisse un intervalle entre deux essais : marteler le panneau IPTV
      // déclenche son anti-leech (401 « indisponible » temporaire).
      if (agentIndex != userAgentOrder.first) {
        await Future<void>.delayed(const Duration(milliseconds: 900));
        if (!mounted || gen != _generation) return false;
      }
      final headers = _resolvedHeaders(url, agentIndex);
      var playbackUri = widget.isLocalFile ? Uri() : Uri.parse(url);
      LocalVideoProxySession? proxySession;
      final protectedRoute = protectedPlaybackRoute(
        needsProtection: needsProtectedPlaybackProxy(
          isLocalFile: widget.isLocalFile,
          suppliedHeaders: widget.headers,
          sessionHeaders: headers,
        ),
        target: playbackUri,
      );
      if (protectedRoute == ProtectedPlaybackRoute.unsupported) {
        _protectedPlaybackUnsupported = true;
        return false;
      }
      final useProxy = protectedRoute == ProtectedPlaybackRoute.proxy;
      if (useProxy) {
        try {
          if (_localVideoProxy == null) {
            try {
              final cache = await VideoCacheManager.instance;
              if (!mounted || gen != _generation) return false;
              _localVideoProxy = LocalVideoProxy(
                cache: cache,
                onError: () => debugPrint('Erreur du relais vidéo local'),
              );
            } catch (_) {
              debugPrint('Cache vidéo indisponible : relais sans cache');
              if (!mounted || gen != _generation) return false;
              _localVideoProxy = LocalVideoProxy(
                onError: () => debugPrint('Erreur du relais vidéo local'),
              );
            }
          }
          final proxy = _localVideoProxy!;
          await proxy.start();
          if (!mounted || gen != _generation) return false;
          proxySession = proxy.openSession(playbackUri, headers: headers);
          playbackUri = proxySession.url;
        } catch (_) {
          debugPrint('Impossible de démarrer le relais vidéo local');
          if (mounted && gen == _generation) {
            _lastErrorDescription = 'Local video proxy unavailable';
          }
          return false;
        }
      }
      // Une seule session de lecture : on attend la fin d'une sonde de pistes
      // en cours avant d'ouvrir le décodeur.
      await waitForProbesIdle();
      if (!mounted || gen != _generation) return false;
      final controller = widget.isLocalFile
          ? VideoPlayerController.file(
              url.startsWith('file:')
                  ? File.fromUri(Uri.parse(url))
                  : File(url),
              videoPlayerOptions: _exclusivePlayback,
            )
          : VideoPlayerController.networkUrl(
              playbackUri,
              httpHeaders: proxySession == null ? headers : const {},
              videoPlayerOptions: _exclusivePlayback,
            );
      if (proxySession != null) _proxySessions[controller] = proxySession;
      if (widget.contentType != PlaybackContentType.live) {
        _checkpoint.restoring = true;
      }
      _controller = controller;
      controller.addListener(_onControllerUpdate);
      _appliedAudioPref = false;
      final initResult = await safeAsync(
        () => controller.initialize().timeout(_probTimeout),
        context: '_tryPlay controller.initialize',
      );
      if (!mounted || gen != _generation || _controller != controller) {
        return true;
      }
      if (initResult.isFailure) {
        if (proxySession?.unsupportedDash == true) {
          _controller = null;
          await _disposeController(controller);
          if (!mounted || gen != _generation) return false;
          _protectedPlaybackUnsupported = true;
          return false;
        }
        final description = controller.value.errorDescription ??
            initResult.errorOrNull?.message;
        if (isPlaybackDecoderError(description)) {
          _lastErrorDescription = description;
          _decoderInitializationError = true;
          _controller = null;
          await _disposeController(controller);
          return false;
        }
        if (host.isNotEmpty &&
            !isPlaybackDecoderError(initResult.errorOrNull)) {
          circuitBreaker.recordFailure(host);
        }
        if (_controller == controller) {
          _disposeController(controller);
          _controller = null;
        } else {
          _disposeController(controller);
        }
        // 401/403 = refus anti-leech, pas un mauvais User-Agent : tourner les
        // agents quadruplerait le volume de requêtes et aggraverait le refus.
        if (PlaybackRateLimit.isRateLimited(initResult.errorOrNull)) {
          _rateLimit.register();
          return false;
        }
        continue;
      }
      if (!mounted || gen != _generation || _controller != controller) {
        _disposeController(controller);
        return true;
      }
      if (controller.value.hasError) {
        if (proxySession?.unsupportedDash == true) {
          _controller = null;
          await _disposeController(controller);
          if (!mounted || gen != _generation) return false;
          _protectedPlaybackUnsupported = true;
          return false;
        }
        debugPrint('Orbit3D video error');
        if (isPlaybackDecoderError(controller.value.errorDescription)) {
          _lastErrorDescription =
              _proxySessions[controller]?.unsupportedDash == true
                  ? protectedPlaybackUnsupported
                  : controller.value.errorDescription;
          _decoderInitializationError = true;
          _controller = null;
          await _disposeController(controller);
          return false;
        }
        if (host.isNotEmpty &&
            !isPlaybackDecoderError(controller.value.errorDescription)) {
          circuitBreaker.recordFailure(host);
        }
        _disposeController(controller);
        _controller = null;
        continue;
      }
      if (widget.contentType != PlaybackContentType.live) {
        final position = _checkpoint.position;
        if (position > Duration.zero) {
          final duration = controller.value.duration;
          if (duration > Duration.zero && position >= duration) {
            _lastErrorDescription = 'Saved position exceeds media duration';
            _disposeController(controller);
            _controller = null;
            return false;
          }
          final result = await safeAsync(
            () => controller.seekTo(position),
            context: 'PlayerScreen.restoreCheckpoint',
          );
          if (!mounted || gen != _generation || _controller != controller) {
            return true;
          }
          if (result.isFailure || controller.value.hasError) {
            _lastErrorDescription = 'Could not restore playback position';
            _disposeController(controller);
            _controller = null;
            return false;
          }
        }
        _checkpoint.restoring = false;
      }
      if (_resumePlaying || widget.contentType == PlaybackContentType.live) {
        final played = await safeAsync(
          () => controller.play(),
          context: 'PlayerScreen.playAfterRestore',
        );
        if (!mounted || gen != _generation || _controller != controller) {
          return true;
        }
        if (played.isFailure || controller.value.hasError) {
          _lastErrorDescription =
              controller.value.errorDescription ?? played.errorOrNull?.message;
          _decoderInitializationError =
              isPlaybackDecoderError(_lastErrorDescription);
          _controller = null;
          await _disposeController(controller);
          return false;
        }
      }
      if (!mounted || gen != _generation || _controller != controller) {
        _disposeController(controller);
        return true;
      }
      // Succès : reset le circuit breaker pour cet hôte
      if (host.isNotEmpty) {
        circuitBreaker.recordSuccess(host);
      }
      _rateLimit.resetAfterSuccess();
      _setStatus(_PlayerStatus.ready);
      _showInfoBrief();
      unawaited(_recordHistory());
      return true;
    }
    return false;
  }
}
