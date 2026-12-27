import 'dart:async';
import 'package:orbit_3d_flutter/core/services/playback_refresh_gate.dart';
import 'package:orbit_3d_flutter/core/services/screen_awake_manager.dart';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';
import 'package:go_router/go_router.dart';
import 'package:orbit_3d_flutter/core/utils/safe_async.dart';

import 'package:orbit_3d_flutter/core/services/night_focus_audio_service.dart';
import 'package:orbit_3d_flutter/features/player/widgets/audio_controls_sheet.dart';
import 'package:orbit_3d_flutter/core/hardware/player_config.dart';
import 'package:orbit_3d_flutter/services/video_decoder_prefs.dart';
import 'package:orbit_3d_flutter/providers/device_profile_provider.dart';
import 'package:orbit_3d_flutter/core/widgets/widgets.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_focus.dart'
    show tvModeNotifierProvider;
import 'package:orbit_3d_flutter/features/player/widgets/delayed_playback_loading.dart';
import 'package:orbit_3d_flutter/features/player/widgets/player_footer_bars.dart';
import 'package:orbit_3d_flutter/features/player/widgets/player_footer_content.dart';
import 'package:orbit_3d_flutter/features/player/widgets/ready_player.dart';
import 'package:orbit_3d_flutter/features/player/widgets/player_error_view.dart';
import 'package:orbit_3d_flutter/features/player/widgets/provider_verification_dialog.dart';
import 'package:orbit_3d_flutter/features/player/widgets/stream_details_sheet.dart';
import 'package:orbit_3d_flutter/features/player/player_route_data.dart';
import 'package:orbit_3d_flutter/features/player/adjacent_player_cache.dart';
import 'package:orbit_3d_flutter/features/player/player_key_policy.dart';
import 'package:orbit_3d_flutter/features/player/playback_checkpoint.dart';
import 'package:orbit_3d_flutter/features/player/playback_error_policy.dart';
import 'package:orbit_3d_flutter/features/player/player_cloudflare.dart';
import 'package:orbit_3d_flutter/features/player/external_playback.dart';
import 'package:orbit_3d_flutter/features/player/playback_history_writer.dart';
import 'package:orbit_3d_flutter/features/player/preload_candidate.dart';
import 'package:orbit_3d_flutter/features/player/player_preloader.dart';
import 'package:orbit_3d_flutter/features/player/playback_progress_writer.dart';
import 'package:orbit_3d_flutter/features/player/playback_rate_limit.dart';
import 'package:orbit_3d_flutter/features/player/saved_audio_track.dart';
import 'package:orbit_3d_flutter/features/player/subtitle_preferences.dart';
import 'package:orbit_3d_flutter/features/player/embedded_subtitle_scanner.dart';
import 'package:orbit_3d_flutter/features/player/decoder_recovery.dart';
import 'package:orbit_3d_flutter/features/player/next_episode.dart';
import 'package:orbit_3d_flutter/models/channel.dart';
import 'package:orbit_3d_flutter/models/series.dart';
import 'package:orbit_3d_flutter/models/subscription.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/providers/advanced_settings_provider.dart';
import 'package:orbit_3d_flutter/providers/recently_watched_provider.dart';
import 'package:orbit_3d_flutter/providers/watched_episodes_provider.dart';
import 'package:orbit_3d_flutter/services/stream_helpers.dart';
import 'package:orbit_3d_flutter/services/stream_prewarm_service.dart';
import 'package:orbit_3d_flutter/services/player_crash_guard.dart';
import 'package:orbit_3d_flutter/services/pip_service.dart';
import 'package:orbit_3d_flutter/services/background_playback_service.dart';
import 'package:orbit_3d_flutter/services/stream_relay.dart';
import 'package:orbit_3d_flutter/services/local_video_proxy.dart';
import 'package:orbit_3d_flutter/services/video_cache_manager.dart';
import 'package:orbit_3d_flutter/services/stall_detector.dart';
import 'package:orbit_3d_flutter/services/embedded_subtitles.dart';
import 'package:orbit_3d_flutter/services/subtitle_controller.dart';
import 'package:orbit_3d_flutter/services/playback_progress_service.dart';
import 'package:orbit_3d_flutter/features/player/widgets/player_subtitle_overlay.dart';
import 'package:orbit_3d_flutter/core/utils/logger_service.dart';
import 'package:orbit_3d_flutter/models/favorite_entry.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';

export 'player_route_data.dart';

part 'player_screen_start.dart';
part 'player_screen_episodes.dart';
part 'player_screen_recovery.dart';

class PlayerScreen extends ConsumerStatefulWidget {
  const PlayerScreen({
    super.key,
    required this.streamUrl,
    this.title,
    this.channels = const [],
    this.initialIndex = 0,
    this.progressId,
    this.initialPositionMs,
    this.contentType = PlaybackContentType.live,
    this.favorite,
    this.posterUrl,
    this.subtitle,
    this.rating,
    this.genre,
    this.year = 0,
    this.seriesName,
    this.episodeLabel,
    this.series,
    this.episode,
    this.vodId,
    this.consecutiveEpisodes = 0,
    this.isLocalFile = false,
    this.headers,
  });

  final String streamUrl;
  final String? title;
  final List<Channel> channels;
  final int initialIndex;
  final String? progressId;
  final int? initialPositionMs;
  final PlaybackContentType contentType;
  final FavoriteEntry? favorite;
  final String? posterUrl;
  final String? subtitle;
  final double? rating;
  final String? genre;
  final int year;
  final String? seriesName;
  final String? episodeLabel;
  final Series? series;
  final Episode? episode;

  /// Identifiant VOD du film (`stream_id`), utilisé pour découvrir les
  /// sous-titres publiés par le panel. `null` pour un flux live ou une série.
  final String? vodId;
  final int consecutiveEpisodes;

  /// Si true, `streamUrl` est un chemin de fichier local (hors-ligne).
  final bool isLocalFile;

  /// Headers HTTP optionnels (pour flux protégés ou fichiers locaux avec auth).
  final Map<String, String>? headers;

  @override
  ConsumerState<PlayerScreen> createState() => PlayerScreenState();
}

enum _PlayerStatus { loading, error, ready }

/// Durée maximale accordée à initialise() avant de basculer sur le
/// prochain User-Agent : évite de bloquer le zapping sur un flux muet.
///
/// Doit rester > somme des back-offs natifs de LoggingDataSource
/// (3 s + 8 s + 20 s = 31 s) : sinon le timeout Dart détruit le contrôleur
/// pendant que le retry natif travaille encore, et le flux est perdu alors
/// que la requête suivante aurait abouti.
const _probTimeout = Duration(seconds: 45);

/// Durée d'affichage de la footerbar avant masquage automatique.
const _footerBarDuration = Duration(seconds: 5);

/// Nombre de variantes d'URL tolérées après un refus anti-leech avant
/// d'abandonner la tentative courante.
const int _maxRateLimitedVariants = 2;

/// Options communes à tous les lecteurs de l'écran.
///
/// `mixWithOthers: false` est la correction du doublage audio au zapping.
///
/// Le plugin natif traduit ce booléen en
/// `exoPlayer.setAudioAttributes(attrs, handleAudioFocus: !isMixMode)`
/// (`third_party/video_player_android/.../VideoPlayer.java:260`). Avec
/// `true`, `handleAudioFocus` vaut `false` : ExoPlayer ne demande **ni**
/// n'abandonne le focus audio. Conséquence mesurée sur le S20 : le
/// `dumpsys audio` ne montrait qu'une entrée `orbit.app`, et surtout aucun
/// `abandonAudioFocus` entre deux zappings — rien n'extinguait donc le lecteur
/// précédent. Comme `_switchTo` met l'ancien contrôleur en cache au lieu de
/// le libérer, et que le réservoir de préchauffage peut conserver un lecteur
/// en cours d'initialisation, deux ExoPlayer de la même chaîne coexistent et
/// leur audio se superpose.
///
/// En passant à `false`, chaque nouveau lecteur prend le focus et fait taire
/// le précédent au niveau du système, même si un contrôleur survit en cache.
/// Les caches des lecteurs adjacents redeviennent sûrs.
final VideoPlayerOptions _exclusivePlayback = VideoPlayerOptions(
  mixWithOthers: false,
  allowBackgroundPlayback: false,
);

class PlayerScreenState extends ConsumerState<PlayerScreen>
    with WidgetsBindingObserver {
  List<Channel> _channels = const [];
  late int _index;
  VideoPlayerController? _controller;
  LocalVideoProxy? _localVideoProxy;
  final _proxySessions = <VideoPlayerController, LocalVideoProxySession>{};
  late final _adjacentPlayers = AdjacentPlayerCache<VideoPlayerController>(
    disposePlayer: (player) => unawaited(_disposeController(player)),
  );

  final PlaybackRateLimit _rateLimit = PlaybackRateLimit();

  /// Piste audio préférée ré-appliquée après l'initialisation du contrôleur.
  bool _appliedAudioPref = false;

  final SubtitlePreferences _subtitlePreferences = SubtitlePreferences();

  final EmbeddedSubtitleScanner<VideoPlayerController> _embeddedScanner =
      EmbeddedSubtitleScanner(
    fetchTracks: (player) =>
        EmbeddedSubtitleBridge(embeddedPlayerId(player)).getTracks(),
  );
  final _preloader = PlayerPreloader<VideoPlayerController>();
  // Un zapping ultérieur doit aussi attendre la pause encore en cours.
  Future<void>? _pendingZapPause;
  _PlayerStatus _status = _PlayerStatus.loading;
  bool _handlingError = false;
  bool _externalPlaybackLaunched = false;
  int? _externalSession;
  bool _externalCompleted = false;
  StreamSubscription<ExternalPlaybackResult>? _externalResultsSubscription;
  bool _greenScreenDetected = false;
  late final PlaybackProgressWriter _progressWriter;
  late final SubtitleController _subtitleController;
  late final WatchedEpisodesNotifier _watchedEpisodes;
  int _autoRecoveryAttempts = 0;
  bool _retrying = false;
  bool _decoderInitializationError = false;
  int? _decoderModeOverride;
  DateTime? _lastRetryTime;
  String? _lastErrorDescription;
  bool _protectedPlaybackUnsupported = false;
  int _generation = 0;
  bool _footerVisible = false;
  bool _playerMenuOpen = false;
  Timer? _footerTimer;
  Timer? _nextEpisodeTimer;
  Episode? _nextEpisode;
  int _nextEpisodeSeconds = 15;
  bool _completionHandled = false;
  Timer? _saveProgressTimer;
  bool _immersive = false;
  late final PlaybackCheckpoint _checkpoint;
  bool _resumePlaying = true;
  bool? _lastKnownPlaying;
  final FocusNode _focusNode = FocusNode(debugLabel: 'PlayerScreen');
  final FocusNode _nextEpisodeFocus = FocusNode(debugLabel: 'NextEpisode');
  final FocusNode _cancelNextEpisodeFocus =
      FocusNode(debugLabel: 'CancelNextEpisode');
  final FocusNode _playPauseFocus = FocusNode(debugLabel: 'PlayerPlayPause');
  final FocusScopeNode _footerScope =
      FocusScopeNode(debugLabel: 'PlayerFooter');
  final FocusScopeNode _playerErrorScope =
      FocusScopeNode(debugLabel: 'PlayerErrors');

  // Picture-in-Picture & lecture en arrière-plan
  final _pipService = PipService();
  final _bgService = BackgroundPlaybackService();
  StreamSubscription<String>? _remoteCommandSub;
  bool? _pipSupported;
  late final PlaybackRefreshLease _refreshLease;

  // Monitoring réseau & stall
  Timer? _monitoringTimer;
  StallDetector? _stallDetector;

  bool get _canZap => _channels.length > 1;
  bool get _hasNext => _canZap && _index < _channels.length - 1;
  bool get _hasPrevious => _canZap && _index > 0;

  String get _activeStreamUrl {
    if (_channels.isEmpty) return widget.streamUrl;
    return _channels[_index].streamUrl.isNotEmpty
        ? _channels[_index].streamUrl
        : widget.streamUrl;
  }

  Channel? get _currentChannel => _channels.isEmpty ? null : _channels[_index];

  /// Titre affiché dans la notification de lecture en arrière-plan.
  String get _playbackTitle => widget.title ?? _currentChannel?.name ?? 'Orbit';

  /// Sous-titre de la notification de lecture en arrière-plan.
  String get _playbackSubtitle {
    final l = AppLocalizations.of(context);
    if (widget.contentType == PlaybackContentType.live) {
      return l.playerLiveInProgress;
    }
    return widget.seriesName ?? widget.episodeLabel ?? l.playerPlaybackInProgress;
  }

  @override
  void initState() {
    super.initState();
    ScreenAwakeManager.instance.setActive(this, true);
    _refreshLease = PlaybackRefreshGate.instance.acquire();
    acquirePlayerSession();
    _progressWriter =
        PlaybackProgressWriter(ref.read(playbackProgressServiceProvider));
    _subtitleController = ref.read(subtitleControllerProvider);
    _watchedEpisodes = ref.read(watchedEpisodesProvider.notifier);
    _checkpoint = PlaybackCheckpoint(widget.initialPositionMs);
    _externalResultsSubscription = externalPlaybackResults.listen((result) {
      if (!mounted || result.session != _externalSession) return;
      _externalSession = null;
      _externalCompleted = result.completed;
      final positionMs = result.positionMs;
      final durationMs = result.durationMs;
      if (positionMs != null &&
          durationMs != null &&
          positionMs >= 0 &&
          durationMs > 0 &&
          positionMs <= durationMs) {
        _checkpoint.observeExternal(
          Duration(milliseconds: positionMs),
          Duration(milliseconds: durationMs),
        );
        _saveProgress(externalResult: true);
      }
      if (_externalPlaybackLaunched && result.completed) {
        if (widget.contentType == PlaybackContentType.vod) {
          _exitAfterMovieEnd();
        } else {
          _offerNextEpisode();
        }
      }
    });
    WidgetsBinding.instance.addObserver(this);
    // Commandes de la MediaSession native (télécommande TV, casque, contrôles
    // de la notification) : reçues quand l'app n'a plus le focus clavier.
    _remoteCommandSub = _bgService.commands.listen(_handleRemoteCommand);
    // Contexte de découverte des sous-titres pour le contenu lu. Renseigné
    // ici (et non au moment de l'appui sur l'icône) pour que la feuille puisse
    // interroger le panel dès son ouverture.
    //
    // `id` n'est renseigné qu'au tout premier cadre : le provider n'est lu
    // qu'à l'ouverture de la feuille, bien après.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final seriesId = widget.series?.id;
      final contentId = seriesId ?? widget.vodId;
      // On écrase TOUJOURS le contexte, y compris par `null`.
      //
      // Sans cela le contexte d'une lecture précédente survivait : lire un
      // film puis ouvrir un flux live (aucun identifiant) faisait interroger
      // le panel pour le film précédent, et la feuille affichait les
      // sous-titres du mauvais contenu. Le retour à `null` est donc la valeur
      // par défaut, pas une casquette.
      if (widget.isLocalFile || contentId == null || contentId.isEmpty) {
        ref.read(activeSubtitleContextProvider.notifier).set(null);
        return;
      }
      ref.read(activeSubtitleContextProvider.notifier).set(
            SubtitleContext(
              contentId: contentId,
              isSeries: seriesId != null,
              // Pour un épisode, la découverte a besoin du stream id brut de
              // l'épisode : `series_id` ne permet pas de synthétiser l'URL d'une
              // piste, et l'écran finissait par n'en proposer aucune.
              streamId:
                  seriesId != null ? (widget.episode?.streamId ?? '') : '',
            ),
          );
    });
    _channels = widget.channels;
    _index = widget.initialIndex;
    if (_channels.isNotEmpty) {
      if (_index < 0) _index = 0;
      if (_index >= _channels.length) _index = _channels.length - 1;
    }
    // Nouvelle lecture (nouvelle PlayerScreen) : le contrôleur de sous-titres
    // est partagé par toute l'app — sans ce reset, la piste externe choisie
    // sur le contenu précédent restait active et son texte s'affichait sur
    // le nouveau contenu.
    ref.read(subtitleControllerProvider).resetForNewContent();
    _initializePlayer();
    _startSaveProgressTimer();
    unawaited(PlayerCrashGuard.begin());
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final supported = await _pipService.isSupported;
      if (mounted) {
        setState(() {
          _pipSupported = supported;
        });
      }
    });
  }

  @override
  void dispose() {
    ScreenAwakeManager.instance.setActive(this, false);
    _externalSession = null;
    unawaited(_externalResultsSubscription?.cancel());
    _embeddedScanner.stop();
    _refreshLease.release();
    releasePlayerSession();
    WidgetsBinding.instance.removeObserver(this);
    _restoreSystemUi();
    _footerTimer?.cancel();
    _nextEpisodeTimer?.cancel();
    _saveProgressTimer?.cancel();
    _monitoringTimer?.cancel();
    _stallDetector?.stop();
    _remoteCommandSub?.cancel();
    _remoteCommandSub = null;
    _bgService.stop();
    _saveProgress(
      preserveOnError: _handlingError ||
          _status == _PlayerStatus.error ||
          (_autoRecoveryAttempts > 0 && _status != _PlayerStatus.ready),
    );
    _focusNode.dispose();
    _nextEpisodeFocus.dispose();
    _cancelNextEpisodeFocus.dispose();
    _playPauseFocus.dispose();
    _footerScope.dispose();
    _playerErrorScope.dispose();
    final disposal = _disposeActive();
    final localProxy = _localVideoProxy;
    if (localProxy != null) {
      unawaited(disposal.whenComplete(localProxy.close));
    }
    _adjacentPlayers.clear();
    _preloader.cancel();
    unawaited(PlayerCrashGuard.end());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _syncImmersive();
      _bgService.stop();
    } else {
      if (_nextEpisodeTimer?.isActive == true) {
        _nextEpisodeTimer?.cancel();
        if (mounted) setState(() {});
      }
      _restoreSystemUi();
      // Lecture active + app non au premier plan (PiP, home, écran éteint) :
      // le foreground service mediaPlayback garde le process vivant (Android 14+).
      if (_controller?.value.isPlaying == true &&
          _status == _PlayerStatus.ready) {
        _bgService.start(
          title: _playbackTitle,
          subtitle: _playbackSubtitle,
          playing: true,
        );
      }
    }
  }

  /// Passe en plein écran immersif (masque status bar + navbar Android)
  /// quand la vidéo joue. Si la footerbar est visible (tap/OK), on attend sa
  /// disparition (timer ~5s) puis on repasse en immersive via _syncImmersive().
  void _syncImmersive() {
    final playing = _status == _PlayerStatus.ready &&
        _controller != null &&
        _controller!.value.isPlaying;
    if (playing && !_immersive && !_footerVisible) {
      _immersive = true;
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      SystemChrome.setSystemUIOverlayStyle(
        const SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.dark,
          systemNavigationBarIconBrightness: Brightness.dark,
        ),
      );
    } else if (!playing && _immersive) {
      _restoreSystemUi();
    }
  }

  /// Affiche la footerbar (et les barres système) pendant [duration] puis la
  /// masque automatiquement. Appelé sur tap écran, touche OK ou zapping.
  void _showFooterBar({
    Duration duration = _footerBarDuration,
    bool focusControls = true,
  }) {
    if (_playerMenuOpen) return;
    _footerTimer?.cancel();
    final firstShow = !_footerVisible;
    _footerVisible = true;
    if (mounted && firstShow) {
      setState(() {});
    }
    if (mounted && focusControls && !_footerScope.hasFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            !_footerVisible ||
            _footerScope.hasFocus ||
            _status != _PlayerStatus.ready ||
            _playerErrorScope.hasFocus) {
          return;
        }
        if (_playPauseFocus.context != null &&
            _playPauseFocus.canRequestFocus) {
          _playPauseFocus.requestFocus();
        }
      });
    }
    _immersive = false;
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    _footerTimer = Timer(duration, () {
      if (!mounted) return;
      _footerVisible = false;
      _footerTimer = null;
      setState(() {});
      if (_status == _PlayerStatus.ready &&
          !_playerErrorScope.hasFocus &&
          !_nextEpisodeFocus.hasFocus &&
          !_cancelNextEpisodeFocus.hasFocus) {
        _focusNode.requestFocus();
      }
      _syncImmersive(); // repasse en immersive si lecture en cours
    });
  }

  /// Masque immédiatement la footerbar (interaction utilisateur explicite).
  void _hideFooterBar() {
    _footerTimer?.cancel();
    _footerTimer = null;
    if (!_footerVisible) return;
    _footerVisible = false;
    _focusNode.requestFocus();
    if (mounted) setState(() {});
    _syncImmersive();
  }

  /// Bascule visible/caché de la footerbar (touche Échap de la télécommande).
  void _toggleFooter() {
    if (_footerVisible) {
      _hideFooterBar();
    } else {
      _showFooterBar();
    }
  }

  Future<void> _openStreamDetails() async {
    final player = _controller;
    if (player == null || _playerMenuOpen) return;
    _playerMenuOpen = true;
    _hideFooterBar();
    try {
      await showStreamDetailsSheet(
        context,
        player,
        widget.progressId ?? widget.streamUrl,
        isLive: widget.contentType == PlaybackContentType.live,
      );
    } finally {
      _playerMenuOpen = false;
      if (mounted) _showFooterBar();
    }
  }

  Future<void> _openAudioSync() async {
    if (_controller == null || _playerMenuOpen) return;
    _playerMenuOpen = true;
    _hideFooterBar();
    try {
      await showAudioControlsSheet(context, focusAudioSync: true);
    } finally {
      _playerMenuOpen = false;
      if (mounted) _showFooterBar();
    }
  }

  /// Restaure la system UI par défaut de l'application (sortie player, pause).
  void _restoreSystemUi() {
    _footerTimer?.cancel();
    _footerTimer = null;
    _footerVisible = false;
    if (!_immersive) return;
    _immersive = false;
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  /// Démarre le timer de sauvegarde périodique de la progression.
  void _startSaveProgressTimer() {
    if (widget.progressId == null) return;
    _saveProgressTimer = Timer.periodic(
      const Duration(seconds: 10),
      (_) => _saveProgress(),
    );
  }

  /// Sauvegarde la position courante de lecture.
  void _saveProgress({
    bool preserveOnError = false,
    bool externalResult = false,
  }) {
    final id = widget.progressId;
    if (id == null) return;
    if (!externalResult &&
        (_externalSession != null || _externalPlaybackLaunched)) {
      return;
    }
    final controller = _controller;
    if (widget.contentType == PlaybackContentType.live) return;
    if (controller != null) _checkpoint.observe(controller.value);
    if (!_checkpoint.hasPosition) return;
    final position = _checkpoint.position;
    final duration = _checkpoint.duration;
    final positionMs = position.inMilliseconds;
    final durationMs = duration.inMilliseconds;

    final series = widget.series;
    final episode = widget.episode;
    _progressWriter.save(
      id: id,
      positionMs: positionMs,
      durationMs: durationMs,
      preserveOnError: preserveOnError,
      markWatched: series != null && episode != null
          ? () => _watchedEpisodes.record(series, episode)
          : null,
    );
  }

  /// Détecte une coupure d'anti-leech fournisseur (ExoPlayer: HTTP 401 /
  /// Source error), distincte d'une simple chaîne indisponible.
  static bool isProviderBlock(String? description) {
    return isPlaybackProviderBlock(description);
  }

  void _showInfoBrief() {
    if (!mounted) return;
    _showFooterBar();
  }

  Future<void> _recordHistory() async {
    await safeAsync<void>(
      () async {
        final entry = playbackHistoryEntry(
          channel: _currentChannel,
          favorite: widget.favorite,
          fallbackStreamUrl: widget.streamUrl,
        );
        if (entry == null) return;
        final recentlyWatched = ref.read(recentlyWatchedProvider.notifier);
        final history = ref.read(historyServiceProvider);
        await writePlaybackHistory(
          entry: entry,
          writeRecent: (value) => recentlyWatched.record(
            value.type,
            value.id,
            value.title,
            posterUrl: value.posterUrl,
            subtitle: value.subtitle,
            streamUrl: value.streamUrl,
          ),
          writeHistory: (value) =>
              history.addEntry(value.type.name, value.title, value.streamUrl),
        );
      },
      context: '_recordHistory',
    );
  }

  /// Bascule directe du maître Night Focus (icône 🌙 de la footerbar).
  Future<void> _toggleNightFocus() async {
    final nf = ref.read(advancedSettingsProvider);
    final next = !nf.nightFocusEnabled;
    await ref.read(advancedSettingsProvider.notifier).setNightFocus(next);
    await NightFocusAudioService.push(
      next,
      dialogueBoostDb: nf.nightFocusDialogueBoost ? 4.0 : 0,
      bassKillerCutoffHz: nf.nightFocusBassKiller ? 120.0 : 0,
      vocalGainDb: nf.nightFocusDialogueBoost ? nf.nightFocusVocalGainDb : 0,
      audioDelayMs: nf.nightFocusAudioShiftMs,
      volumeNormalization: nf.nightFocusVolumeNormalization,
    );
  }

  void _togglePlayPause() {
    final controller = _controller;
    if (controller == null) return;
    final playing = controller.value.isPlaying;
    debugPrint(
      'Orbit3D toggle: isPlaying=$playing pos=${controller.value.position}',
    );
    setState(() {
      playing ? controller.pause() : controller.play();
    });
    if (playing) _bgService.stop();
    _syncImmersive();
    _showFooterBar();
  }

  /// Bascule en fenêtre flottante Picture-in-Picture avec le ratio de la vidéo.
  Future<void> _enterPip() async {
    final size = _controller?.value.size;
    var width = size?.width.round() ?? 16;
    var height = size?.height.round() ?? 9;
    if (width <= 0 || height <= 0) {
      width = 16;
      height = 9;
    }
    final entered = await _pipService.enter(width: width, height: height);
    if (!entered && mounted) {
      final l = AppLocalizations.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l.pipUnavailable),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  /// Sortie propre du lecteur : arrêt immédiat du flux (audio + vidéo),
  /// libération des contrôleurs, puis retour go_router.
  void _requestExit() {
    _cleanup();
    if (!mounted) return;
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/home');
    }
  }

  /// Nettoyage complet sans navigation (pour back handling système/geste).
  /// Appelé par WithBackHandling.custom() depuis la route.
  void cleanup() {
    _cleanup();
  }

  Future<void> _cleanup() {
    _generation++;
    _externalSession = null;
    _embeddedScanner.stop();
    _restoreSystemUi();
    _footerTimer?.cancel();
    _nextEpisodeTimer?.cancel();
    _saveProgressTimer?.cancel();
    _saveProgress();
    final disposal = _disposeActive();
    _adjacentPlayers.clear();
    _preloader.cancel();
    return disposal;
  }

  /// Applique une commande issue de la MediaSession native (notification,
  /// télécommande TV, casque Bluetooth). Le natif ne connaît pas l'état réel du
  /// lecteur : le traitement est donc idempotent (« play » alors qu'on joue
  /// déjà ne relance rien).
  void _handleRemoteCommand(String command) {
    if (!mounted) return;
    switch (command) {
      case 'play':
        {
          final controller = _controller;
          if (controller != null && !controller.value.isPlaying) {
            setState(() => controller.play());
            _syncImmersive();
          }
        }
      case 'pause':
        {
          final controller = _controller;
          if (controller != null && controller.value.isPlaying) {
            setState(() => controller.pause());
            _syncImmersive();
          }
        }
      case 'stop':
        {
          final controller = _controller;
          if (controller != null && controller.value.isPlaying) {
            setState(() => controller.pause());
            _syncImmersive();
          }
          _bgService.stop();
        }
      case 'next':
        _goNext();
      case 'previous':
        _goPrevious();
    }
  }

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    if (_status != _PlayerStatus.ready || _playerErrorScope.hasFocus) {
      return KeyEventResult.ignored;
    }
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final decision = resolvePlayerKey(
      key: event.logicalKey,
      repeat: event is KeyRepeatEvent,
      isLive: widget.contentType == PlaybackContentType.live,
      footerVisible: _footerVisible,
      footerHasFocus: _footerScope.hasFocus,
      nextEpisodeHasFocus: _nextEpisodeFocus.hasFocus,
      isPlaying: event.logicalKey == LogicalKeyboardKey.mediaPlay ||
              event.logicalKey == LogicalKeyboardKey.mediaPause
          ? _controller?.value.isPlaying ?? false
          : false,
    );
    if (decision.refreshFooter) _showFooterBar();
    switch (decision.action) {
      case PlayerKeyAction.ignored:
        return KeyEventResult.ignored;
      case PlayerKeyAction.handled:
        break;
      case PlayerKeyAction.nextEpisode:
        unawaited(_playNextEpisode());
      case PlayerKeyAction.previousUnfocused:
        _goPrevious(focusControls: false);
      case PlayerKeyAction.nextUnfocused:
        _goNext(focusControls: false);
      case PlayerKeyAction.showFooter:
        _showFooterBar();
      case PlayerKeyAction.previous:
        _goPrevious();
      case PlayerKeyAction.next:
        _goNext();
      case PlayerKeyAction.togglePlayback:
        _togglePlayPause();
      case PlayerKeyAction.showDetails:
        unawaited(_openStreamDetails());
      case PlayerKeyAction.seekForward:
        _seekBy(const Duration(seconds: 30));
        _showFooterBar();
      case PlayerKeyAction.seekBackward:
        _seekBy(const Duration(seconds: -30));
        _showFooterBar();
      case PlayerKeyAction.toggleFooter:
        _toggleFooter();
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    // Peut être null pendant une reprise d'erreur (`_handleActiveError` dispose
    // le contrôleur avant de rebasculer le statut) : un `!` ici transformait le
    // zapping en « Null check operator used on a null value » dès qu'un rebuild
    // (auto-masquage du footer, listener) survenait dans cette fenêtre. Le
    // status `ready` sans contrôleur devient un état de chargement silencieux.
    final player = _controller;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Focus(
        focusNode: _focusNode,
        autofocus: true,
        onKeyEvent: _onKeyEvent,
        child: Center(
          child: Padding(
            padding: _status == _PlayerStatus.ready && player != null ||
                    _status == _PlayerStatus.loading
                ? EdgeInsets.zero
                : const EdgeInsets.all(16),
            child: switch (_status) {
              _PlayerStatus.loading =>
                widget.contentType == PlaybackContentType.live
                    ? const VideoLoadingState()
                    : DelayedPlaybackLoading(
                        key: ValueKey(_generation),
                        onRetry: _retry,
                      ),
              _PlayerStatus.error => PlayerErrorView(
                  externalPlaybackLaunched: _externalPlaybackLaunched,
                  greenScreenDetected: _greenScreenDetected,
                  errorDescription: _lastErrorDescription,
                  contentType: widget.contentType,
                  onRetry: _retry,
                  onProviderWebsite: _openProviderWebsite,
                  nextEpisodeTitle: _externalNextEpisode?.title,
                  nextEpisodeSeconds: _nextEpisodeTimer?.isActive == true
                      ? _nextEpisodeSeconds
                      : null,
                  nextEpisodeFocus: _nextEpisodeFocus,
                  cancelNextEpisodeFocus: _cancelNextEpisodeFocus,
                  onNextEpisode:
                      _externalPlaybackLaunched && _externalNextEpisode != null
                          ? _playExternalNextEpisode
                          : null,
                  onCancelNextEpisode: _externalPlaybackLaunched &&
                          _nextEpisodeTimer?.isActive == true
                      ? _cancelNextEpisode
                      : null,
                ),
              _PlayerStatus.ready => player != null
                  ? Stack(
                      fit: StackFit.expand,
                      children: [
                        Focus(
                          canRequestFocus: false,
                          skipTraversal: true,
                          onKeyEvent: (_, event) {
                            if (!_playerErrorScope.hasFocus &&
                                event is KeyDownEvent &&
                                (event.logicalKey ==
                                        LogicalKeyboardKey.select ||
                                    event.logicalKey ==
                                        LogicalKeyboardKey.enter ||
                                    event.logicalKey ==
                                        LogicalKeyboardKey.numpadEnter)) {
                              _showFooterBar();
                            }
                            return KeyEventResult.ignored;
                          },
                          child: FocusScope(
                            node: _playerErrorScope,
                            child: ReadyPlayer(
                              controller: player,
                              onTap: _showFooterBar,
                              streamUrl: _activeStreamUrl,
                              onRetry: _retry,
                              onGreenScreenDetected: _onGreenScreenDetected,
                              watchBuffering: widget.contentType !=
                                  PlaybackContentType.live,
                            ),
                          ),
                        ),
                        PlayerSubtitleOverlay(controller: player),
                        if (_footerVisible)
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            child: FocusScope(
                              node: _footerScope,
                              onKeyEvent: (_, event) {
                                if (event is KeyDownEvent) _showFooterBar();
                                return KeyEventResult.ignored;
                              },
                              child: ContentFooterBar(
                                child: PlayerFooterContent(
                                  controller: player,
                                  contentType: widget.contentType,
                                  streamUrl: widget.streamUrl,
                                  progressId: widget.progressId,
                                  channel: _currentChannel,
                                  title: widget.title,
                                  subtitle: widget.subtitle,
                                  seriesName: widget.seriesName,
                                  episodeLabel: widget.episodeLabel,
                                  rating: widget.rating,
                                  genre: widget.genre,
                                  index: _index,
                                  total: _channels.length,
                                  onExit: _requestExit,
                                  onPrevious: _hasPrevious ? _goPrevious : null,
                                  onNext: _hasNext ? _goNext : null,
                                  onTogglePlayPause: _togglePlayPause,
                                  playPauseFocusNode: _playPauseFocus,
                                  onPip:
                                      _pipSupported == true ? _enterPip : null,
                                  onSeekBack30: () =>
                                      _seekBy(const Duration(seconds: -30)),
                                  onSeekForward30: () =>
                                      _seekBy(const Duration(seconds: 30)),
                                  onToggleNightFocus: _toggleNightFocus,
                                  onAudioSync: _openAudioSync,
                                  onDetailsPressed: _openStreamDetails,
                                  onProgressInteraction: () =>
                                      _showFooterBar(focusControls: false),
                                ),
                              ),
                            ),
                          ),
                        if (_nextEpisode != null)
                          Positioned(
                            left: 16,
                            right: 16,
                            bottom: _footerVisible ? 130 : 24,
                            child: Align(
                              alignment: Alignment.bottomRight,
                              child: Focus(
                                canRequestFocus: false,
                                onKeyEvent: (_, event) {
                                  if (event is! KeyDownEvent) {
                                    return KeyEventResult.ignored;
                                  }
                                  final key = event.logicalKey;
                                  final isRtl = Directionality.of(context) ==
                                      TextDirection.rtl;
                                  final towardCancel = isRtl
                                      ? LogicalKeyboardKey.arrowLeft
                                      : LogicalKeyboardKey.arrowRight;
                                  final towardNext = isRtl
                                      ? LogicalKeyboardKey.arrowRight
                                      : LogicalKeyboardKey.arrowLeft;
                                  if (key == towardCancel &&
                                      _nextEpisodeFocus.hasFocus) {
                                    _cancelNextEpisodeFocus.requestFocus();
                                    return KeyEventResult.handled;
                                  }
                                  if (key == towardNext &&
                                      _cancelNextEpisodeFocus.hasFocus) {
                                    _nextEpisodeFocus.requestFocus();
                                    return KeyEventResult.handled;
                                  }
                                  if ((key == LogicalKeyboardKey.select ||
                                          key == LogicalKeyboardKey.enter ||
                                          key ==
                                              LogicalKeyboardKey.gameButtonA) &&
                                      _cancelNextEpisodeFocus.hasFocus) {
                                    _cancelNextEpisode();
                                    return KeyEventResult.handled;
                                  }
                                  return KeyEventResult.ignored;
                                },
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Flexible(
                                      child: FilledButton(
                                        focusNode: _nextEpisodeFocus,
                                        onPressed: _playNextEpisode,
                                        child: Text(
                                          _nextEpisodeTimer?.isActive == true
                                              ? AppLocalizations.of(context)
                                                  .playerNextEpisodeCountdown(
                                                  _nextEpisode!.title,
                                                  _nextEpisodeSeconds,
                                                )
                                              : AppLocalizations.of(context)
                                                  .playerNextEpisode(
                                                  _nextEpisode!.title,
                                                ),
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    OutlinedButton(
                                      focusNode: _cancelNextEpisodeFocus,
                                      onPressed: _cancelNextEpisode,
                                      child: Text(
                                        AppLocalizations.of(context).cancel,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    )
                  : const VideoLoadingState(),
            },
          ),
        ),
      ),
    );
  }
}
