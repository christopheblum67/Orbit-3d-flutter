import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:orbit_3d_flutter/core/services/refresh_steps_controller.dart';
import 'package:orbit_3d_flutter/core/utils/app_log.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_safe_area.dart';
import 'package:orbit_3d_flutter/features/startup/app_restart.dart';
import 'package:orbit_3d_flutter/features/startup/widgets/refresh_progress_view.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/services/api_service.dart';
import 'package:orbit_3d_flutter/services/catalog_db.dart';

/// Ouvre l'écran de mise à jour et rend `true` si une source a répondu, `false`
/// si aucune n'a répondu ou `null` si l'utilisateur l'a quitté prématurément.
///
/// À utiliser par l'accueil : au lancement quand les données ont plus de 8 h
/// ([HomeScreen] → `_autoRefreshIfStale`), et sur le bouton « Mettre à jour ».
/// On pousse sur le Navigator racine pour couvrir toute la coquille
/// (`HomeShell`) sans perturber la navigation du routeur.
Future<bool?> showRefreshProgress(BuildContext context) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  final result = await navigator.push<bool>(
    MaterialPageRoute<bool>(
      fullscreenDialog: true,
      builder: (_) => const RefreshProgressScreen(),
    ),
  );
  return result;
}

// Les séries (≈ 14 000 titres) passent avant les films (≈ 100 000) : l'écriture
// des films en base dure plusieurs minutes et retient le verrou de traitement
// des catalogues, la mise à jour des séries attendait derrière.
//
// Le Replay n'en fait pas partie : comme au démarrage, il se charge à la
// demande quand on ouvre une chaîne (≈ 196 s sur la TV, mesurés, pour un écran
// que presque personne n'ouvre). Son cache est seulement invalidé ci-dessous.
const _refreshSteps = {
  StartupStep.live,
  StartupStep.series,
  StartupStep.movies,
  StartupStep.radio,
  StartupStep.epg,
};

/// Sources dont l'échec interdit d'horodater la mise à jour : sinon le garde-fou
/// de fraîcheur (8 h) masquerait un lot resté incomplet.
const _criticalSteps = {
  StartupStep.live,
  StartupStep.series,
  StartupStep.movies,
};

final _activeRefreshLeases = <Object>{};
final _refreshRunning = Expando<bool>('catalogRefreshRunning');
final _silentRefresh = Expando<Future<bool>>('silentCatalogRefresh');

/// Vrai tant qu'une mise à jour des catalogues est en cours pour ce conteneur.
/// Une seconde mise à jour invalide les chargements de la première et les fait
/// échouer (`ProviderDisposedException`) : on ne les empile jamais.
bool isCatalogRefreshRunning(ProviderContainer container) =>
    _refreshRunning[container] == true;

class _CatalogRefreshLease {
  final Object _token = Object();

  void acquire() {
    _activeRefreshLeases.add(_token);
    ApiService.bypassCatalogCache = true;
  }

  void release() {
    if (_activeRefreshLeases.remove(_token)) {
      ApiService.bypassCatalogCache = _activeRefreshLeases.isNotEmpty;
    }
  }
}

/// Régénère les cinq sources sans aucune fenêtre : utilisé au lancement quand
/// les données sont périmées. Rend `true` si au moins une source a répondu.
///
/// Un appel pendant qu'une mise à jour silencieuse est déjà en cours rejoint
/// celle-ci au lieu d'en relancer une seconde.
Future<bool> runSilentRefresh({
  required ProviderContainer container,
  required bool Function() isMounted,
}) {
  final running = _silentRefresh[container];
  if (running != null) return running;
  final future = _runSilentRefresh(container: container, isMounted: isMounted);
  _silentRefresh[container] = future;
  unawaited(
    future
        .whenComplete(() => _silentRefresh[container] = null)
        .catchError((_) => false),
  );
  return future;
}

Future<bool> _runSilentRefresh({
  required ProviderContainer container,
  required bool Function() isMounted,
}) async {
  final controller = RefreshStepsController(steps: _refreshSteps);
  try {
    final responded = await performCatalogRefresh(
      ref: container,
      controller: controller,
      isMounted: isMounted,
      mode: 'silent',
    );
    return responded > 0;
  } finally {
    controller.dispose();
  }
}

/// Invalide puis recharge les sources, et horodate la mise à jour si au moins
/// l'une a répondu. Rend le nombre de sources ayant répondu.
Future<int> performCatalogRefresh({
  required ProviderContainer ref,
  required RefreshStepsController controller,
  required bool Function() isMounted,
  String mode = 'manual',
}) =>
    _performCatalogRefresh(
      ref: ref,
      controller: controller,
      isMounted: isMounted,
      mode: mode,
    );

Future<int> _performCatalogRefresh({
  required ProviderContainer ref,
  required RefreshStepsController controller,
  required bool Function() isMounted,
  String mode = 'manual',
  _CatalogRefreshLease? lease,
}) async {
  var responded = 0;
  final subscriptionId = ref.read(activeSubscriptionProvider)?.id;
  final parsingSubscription =
      ref.read(m3uParsingEventsProvider).stream.listen((_) {
    if (isMounted() &&
        ref.read(activeSubscriptionProvider)?.id == subscriptionId) {
      controller.markPlaylistParsing();
    }
  });
  // Les providers peuvent encore être observés ou conservés pour le repli :
  // les invalider garantit un vrai rafraîchissement réseau.
  logDiag('REFRESH mode=$mode providers=invalidate start');
  final refreshLease = lease ?? _CatalogRefreshLease();
  final releaseQueue = ref.read(catalogReleaseQueueProvider);
  refreshLease.acquire();
  _refreshRunning[ref] = true;
  _updateRefreshStatus(ref, (status) => status.started());
  try {
    ref.invalidate(liveChannelsAllProvider);
    ref.invalidate(moviesProvider);
    ref.invalidate(seriesProvider);
    ref.invalidate(radioChannelsProvider);
    ref.invalidate(m3uPlaylistProvider);
    ref.invalidate(replaysProvider);

    await controller.run((step) async {
      if (!isMounted()) return;
      final List<dynamic> list = switch (step) {
        StartupStep.live => await ref.read(liveChannelsProvider.future),
        StartupStep.movies => await ref.read(moviesProvider.future),
        StartupStep.series => await ref.read(seriesProvider.future),
        StartupStep.radio => await ref.read(radioChannelsProvider.future),
        StartupStep.replay => const [],
        StartupStep.epg => await _refreshEpg(ref, isMounted),
        StartupStep.ai => const [],
      };
      logDiag('REFRESH dataset=${step.name} itemCount=${list.length}');
      if (list.isNotEmpty) responded++;
    });
  } finally {
    unawaited(parsingSubscription.cancel());
    refreshLease.release();
    _refreshRunning[ref] = false;
    _updateRefreshStatus(ref, (status) => status.aborted());
    releaseQueue.flush();
  }

  if (!isMounted()) {
    _updateRefreshStatus(ref, (status) => status.aborted());
    return responded;
  }

  // N'horodate que si au moins une source a répondu ET qu'aucun catalogue
  // (live, films, séries) n'a échoué : sinon l'étiquette « à jour depuis »
  // mentirait et le garde-fou de 8 h empêcherait de réessayer.
  final failedCatalogs =
      controller.failedSteps.where(_criticalSteps.contains).toSet();
  final stamp = responded > 0 && failedCatalogs.isEmpty;
  if (stamp &&
      subscriptionId != null &&
      subscriptionId.isNotEmpty &&
      ref.read(activeSubscriptionProvider)?.id == subscriptionId) {
    ref
        .read(lastRefreshTimestampProvider.notifier)
        .setTimestamp(DateTime.now(), subscriptionId: subscriptionId);
  }
  // Alerte de l'accueil : un lot qui n'a rien rafraîchi (aucune source n'a
  // répondu) ou dont un catalogue a échoué.
  final problems = stamp
      ? const <StartupStep>{}
      : (failedCatalogs.isEmpty ? _criticalSteps : failedCatalogs);
  _updateRefreshStatus(ref, (status) => status.finished(problems));
  logDiag(
    'REFRESH mode=$mode complete responded=$responded '
    'timestampUpdated=$stamp '
    'failed=${problems.map((step) => step.name).join(',')}',
  );
  return responded;
}

void _updateRefreshStatus(
  ProviderContainer ref,
  void Function(RefreshStatusNotifier status) update,
) {
  try {
    update(ref.read(refreshStatusProvider.notifier));
  } on StateError {
    // Conteneur déjà détruit (fermeture de l'app) : rien à signaler.
  }
}

Future<List<dynamic>> _refreshEpg(
  ProviderContainer ref,
  bool Function() isMounted,
) async {
  final cache = ref.read(epgDataCacheProvider);
  final api = ref.read(apiServiceProvider);
  final programs = await cache.loadFull(api, forceRefresh: true);
  if (isMounted()) ref.invalidate(epgProgramsProvider);
  return programs;
}

/// Écran plein écran de régénération des flux.
///
/// Réutilise `RefreshProgressView` (les mêmes 4 icônes + barre que l'écran de
/// démarrage) et un [RefreshStepsController] dont chaque étape invalide puis
/// attend le provider Riverpod correspondant : contrairement à un simple
/// rechargement « caché », l'interface se met bien à jour avec les nouvelles
/// données à la fin.
class RefreshProgressScreen extends ConsumerStatefulWidget {
  const RefreshProgressScreen({super.key});

  @override
  ConsumerState<RefreshProgressScreen> createState() =>
      _RefreshProgressScreenState();
}

class _RefreshProgressScreenState extends ConsumerState<RefreshProgressScreen> {
  late final RefreshStepsController _controller;
  Timer? _stallTimer;
  bool _refreshStalled = false;
  bool _leaving = false;
  final _lease = _CatalogRefreshLease();

  @override
  void initState() {
    super.initState();
    _controller = RefreshStepsController(steps: _refreshSteps)
      ..addListener(_onProgress);
    CatalogDb.writeProgress.addListener(_onWriteProgress);
    _armStallTimer();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _run();
    });
  }

  @override
  void dispose() {
    _lease.release();
    _stallTimer?.cancel();
    _controller.removeListener(_onProgress);
    CatalogDb.writeProgress.removeListener(_onWriteProgress);
    _controller.dispose();
    super.dispose();
  }

  void _onProgress() {
    if (!mounted) return;
    _stallTimer?.cancel();
    setState(() => _refreshStalled = false);
    _armStallTimer();
  }

  /// Une longue écriture du catalogue en base reste active : voir
  /// `StartupSplashScreen._onWriteProgress`.
  void _onWriteProgress() {
    if (!mounted || _controller.isFinished) return;
    if (_refreshStalled) setState(() => _refreshStalled = false);
    _armStallTimer();
  }

  void _armStallTimer() {
    _stallTimer?.cancel();
    if (_controller.isFinished) return;
    _stallTimer = Timer(kRefreshStallTimeout, () {
      if (mounted && !_controller.isFinished) {
        setState(() => _refreshStalled = true);
      }
    });
  }

  void _leaveLoading(String destination) {
    if (_leaving) return;
    _leaving = true;
    _lease.release();
    final router = GoRouter.of(context);
    Navigator.of(context, rootNavigator: true).pop<bool?>();
    router.go(destination);
  }

  Future<void> _run() async {
    final container = ProviderScope.containerOf(context, listen: false);
    // Une mise à jour silencieuse déjà lancée : on la rejoint plutôt que de
    // l'invalider et de la faire échouer.
    final running = _silentRefresh[container];
    final responded = running != null
        ? (await running ? 1 : 0)
        : await _performCatalogRefresh(
            ref: container,
            controller: _controller,
            isMounted: () => mounted && !_leaving,
            lease: _lease,
          );
    if (!mounted || _leaving) return;
    Navigator.of(context).pop(responded > 0);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Scaffold(
      backgroundColor: const Color(0xFF0E1117),
      body: TvSafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 900),
            child: RefreshProgressView(
              percent: _controller.percent,
              currentStep: _controller.currentStep,
              doneSteps: _controller.doneSteps,
              isFinished: _controller.isFinished,
              title: _controller.isParsingPlaylist
                  ? l.startupParsingPlaylist
                  : null,
              failureMessage: _refreshStalled
                  ? _stalledMessage(l, _controller.currentStep)
                  : null,
              onOpenHome: _refreshStalled ? () => _leaveLoading('/home') : null,
              onOpenSubscriptions: _refreshStalled
                  ? () => _leaveLoading('/subscriptions')
                  : null,
              onRestart: _refreshStalled ? restartApp : null,
            ),
          ),
        ),
      ),
    );
  }

  String _stalledMessage(AppLocalizations l, StartupStep? step) {
    final label = step == null ? l.startupRefresh : refreshStepLabel(l, step);
    return l.startupRefreshStalled(label, kRefreshStallTimeout.inSeconds);
  }
}
