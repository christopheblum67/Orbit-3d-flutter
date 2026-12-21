import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:orbit_3d_flutter/core/widgets/tv_key_handler_wrapper.dart';
import 'package:orbit_3d_flutter/core/widgets/media_card.dart'
    show mediaCardPosterDecodeWidth;
import 'package:orbit_3d_flutter/core/widgets/tv_focus.dart';
import 'package:orbit_3d_flutter/core/widgets/home_clock.dart';
import 'package:orbit_3d_flutter/core/widgets/app_version_label.dart';
import 'package:orbit_3d_flutter/core/services/refresh_freshness.dart';
import 'package:orbit_3d_flutter/core/services/refresh_steps_controller.dart'
    show StartupStep;
import 'package:orbit_3d_flutter/core/utils/startup_poster_warmup.dart';
import 'package:orbit_3d_flutter/core/utils/startup_trace.dart';
import 'package:orbit_3d_flutter/core/widgets/profile_avatar.dart';
import 'package:orbit_3d_flutter/features/startup/refresh_progress_screen.dart';
import 'package:orbit_3d_flutter/features/startup/widgets/refresh_progress_view.dart'
    show refreshStepLabel;
import 'package:orbit_3d_flutter/models/subscription.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/providers/favorites_provider.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';

part 'home_screen_widgets.dart';

/// Dernière tuile du carrousel sélectionnée, conservée entre deux visites de
/// l'accueil : au retour d'une section, le focus revient sur la tuile quittée
/// au lieu de repartir sur la première.
class HomeCarouselMemory {
  int index = 0;
}

final homeCarouselMemoryProvider =
    Provider<HomeCarouselMemory>((ref) => HomeCarouselMemory());

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  /// Délai de la mise à jour silencieuse après le lancement quand le profil a
  /// activé le démarrage rapide.
  @visibleForTesting
  static Duration startupRefreshDelay = const Duration(minutes: 1);

  /// Délai avant le préchauffage du cache d'affiches (laisse l'accueil
  /// s'afficher d'abord) ; `null` le désactive.
  @visibleForTesting
  static Duration? posterWarmupDelay = const Duration(seconds: 3);

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen>
    with WidgetsBindingObserver {
  PageController? _pageController;
  bool? _portraitPhone;
  final Map<String, FocusNode> _carouselFocusNodes = {};
  final FocusNode _subscriptionFocus =
      FocusNode(debugLabel: 'Home subscription');
  final FocusNode _bottomBarFocus = FocusNode(debugLabel: 'Home update');
  final FocusNode _profileFocus = FocusNode(debugLabel: 'Home profile');
  final FocusNode _settingsFocus = FocusNode(debugLabel: 'Home settings');
  double _currentPage = 0.0;
  String? _focusedCarouselRoute;
  late final HomeCarouselMemory _memory = ref.read(homeCarouselMemoryProvider);
  int _focusMoveGeneration = 0;
  bool _autoRefreshing = false;
  // Première arrivée sur l'accueil = lancement de l'appli (utile quand le
  // profil a désactivé le démarrage rapide).
  static DateTime? _launchedAt;
  Timer? _startupRefreshTimer;
  Timer? _posterWarmupTimer;
  String? _pendingRefreshMessage;
  String? _pendingRefreshSubscriptionId;
  GoRouter? _router;
  @override
  void initState() {
    super.initState();
    _launchedAt ??= DateTime.now();
    _currentPage = _memory.index.toDouble();
    WidgetsBinding.instance.addObserver(this);
    // GARDE-FOU « à jour depuis » : le démarrage rapide (profil restauré →
    // /home) court-circuite l'écran de démarrage, donc ni le catalogue ni
    // l'horodatage n'étaient rechargés (affichage resté à « 98 h »). On
    // relance une mise à jour silencieuse au premier frame si les données
    // datent de plus de 8 h.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      StartupTrace.mark('home_first_frame');
      if (mounted) {
        _showPendingRefreshMessage();
        _autoRefreshIfStale();
        _schedulePosterWarmup();
      }
    });
  }

  /// Préchauffe le cache d'affiches (Films, Séries, favoris) pendant que
  /// l'utilisateur est encore sur l'accueil.
  void _schedulePosterWarmup() {
    final delay = HomeScreen.posterWarmupDelay;
    if (delay == null || _posterWarmupTimer != null) return;
    _posterWarmupTimer = Timer(delay, () {
      if (!mounted) return;
      unawaited(
        startStartupPosterWarmup(
          ref,
          decodeWidth: mediaCardPosterDecodeWidth(context),
        ),
      );
    });
  }

  void _showPendingRefreshMessage() {
    final message = _pendingRefreshMessage;
    if (message == null) return;
    if (ref.read(activeSubscriptionProvider)?.id !=
        _pendingRefreshSubscriptionId) {
      _pendingRefreshMessage = null;
      return;
    }
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if ((lifecycle != null && lifecycle != AppLifecycleState.resumed) ||
        _router?.routeInformationProvider.value.uri.path != '/home' ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    _pendingRefreshMessage = null;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text(message),
        duration: const Duration(seconds: 4),
      ),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final size = MediaQuery.sizeOf(context);
    final portraitPhone = size.width < 600 && size.height > size.width;
    if (_portraitPhone != portraitPhone) {
      final previous = _pageController;
      final page = _currentPage.round();
      _currentPage = page.toDouble();
      _portraitPhone = portraitPhone;
      final controller = PageController(
        initialPage: page,
        viewportFraction: portraitPhone ? 0.68 : 0.38,
      );
      controller.addListener(() {
        final value = controller.page ?? 0.0;
        if (!mounted ||
            !identical(_pageController, controller) ||
            (_currentPage - value).abs() < 0.0001) {
          return;
        }
        if (SchedulerBinding.instance.schedulerPhase ==
            SchedulerPhase.persistentCallbacks) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted &&
                identical(_pageController, controller) &&
                controller.hasClients) {
              setState(() => _currentPage = controller.page ?? value);
            }
          });
        } else {
          setState(() => _currentPage = value);
        }
      });
      _pageController = controller;
      if (previous != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => previous.dispose());
      }
    }
    final router = GoRouter.of(context);
    if (_router != router) {
      _router?.routeInformationProvider.removeListener(_onRouteChanged);
      _router = router;
      router.routeInformationProvider.addListener(_onRouteChanged);
    }
  }

  void _onRouteChanged() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _showPendingRefreshMessage();
        _autoRefreshIfStale();
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _onRouteChanged();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _startupRefreshTimer?.cancel();
    _posterWarmupTimer?.cancel();
    _router?.routeInformationProvider.removeListener(_onRouteChanged);
    _pageController?.dispose();
    for (final focusNode in _carouselFocusNodes.values) {
      focusNode.dispose();
    }
    _carouselFocusNodes.clear();
    _subscriptionFocus.dispose();
    _bottomBarFocus.dispose();
    _profileFocus.dispose();
    _settingsFocus.dispose();
    super.dispose();
  }

  String _carouselItemKey(_OrbitItem item) => item.route ?? item.title;

  FocusNode _focusNodeFor(_OrbitItem item) {
    final key = _carouselItemKey(item);
    return _carouselFocusNodes.putIfAbsent(
      key,
      () => FocusNode(debugLabel: 'Home carousel: ${item.title}'),
    );
  }

  KeyEventResult _handleCarouselKey(
    List<_OrbitItem> items,
    KeyEvent event,
  ) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowDown ||
        event.logicalKey == LogicalKeyboardKey.arrowLeft ||
        event.logicalKey == LogicalKeyboardKey.arrowRight) {
      ref.read(tvModeNotifierProvider).enable();
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      _focusMoveGeneration++;
      _profileFocus.requestFocus();
      return KeyEventResult.handled;
    }
    final direction = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowLeft => -1,
      LogicalKeyboardKey.arrowRight => 1,
      _ => 0,
    };
    if (direction == 0) return KeyEventResult.ignored;

    final currentIndex = items.indexWhere(
      (item) => _carouselItemKey(item) == _focusedCarouselRoute,
    );
    if (currentIndex < 0 || items.isEmpty) {
      return KeyEventResult.ignored;
    }
    final nextIndex = (currentIndex + direction + items.length) % items.length;

    final nextItem = items[nextIndex];
    final nextNode = _focusNodeFor(nextItem);
    _focusedCarouselRoute = _carouselItemKey(nextItem);
    final generation = ++_focusMoveGeneration;
    if ((direction < 0 && currentIndex == 0) ||
        (direction > 0 && currentIndex == items.length - 1)) {
      _pageController!.jumpToPage(nextIndex);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && generation == _focusMoveGeneration) {
          nextNode.requestFocus();
        }
      });
      return KeyEventResult.handled;
    }
    _pageController!
        .animateToPage(
      nextIndex,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    )
        .then((_) {
      if (mounted && generation == _focusMoveGeneration) {
        nextNode.requestFocus();
      }
    });
    return KeyEventResult.handled;
  }

  Future<void> _confirmExit(BuildContext context) async {
    final l = AppLocalizations.of(context);
    final shouldExit = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) {
        final scheme = Theme.of(dialogContext).colorScheme;
        ButtonStyle style(Color foreground) => ButtonStyle(
              foregroundColor: WidgetStatePropertyAll(foreground),
              textStyle: const WidgetStatePropertyAll(
                TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              padding: const WidgetStatePropertyAll(
                EdgeInsets.symmetric(horizontal: 22, vertical: 12),
              ),
              backgroundColor: WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.focused)
                    ? scheme.primary.withValues(alpha: 0.18)
                    : null,
              ),
              side: WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.focused)
                    ? BorderSide(color: scheme.primary, width: 3)
                    : const BorderSide(color: Colors.transparent, width: 3),
              ),
            );
        return AlertDialog(
          icon: Icon(
            Icons.power_settings_new_rounded,
            color: scheme.primary,
            size: 32,
          ),
          title: Text(l.exitDialogTitle),
          content: Text(
            l.exitDialogMessage,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 16),
          ),
          actionsAlignment: MainAxisAlignment.center,
          actions: [
            // Le bouton sûr reçoit le focus : un OK réflexe ne quitte pas.
            TextButton(
              autofocus: true,
              style: style(scheme.onSurface),
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l.exitStayAction),
            ),
            TextButton(
              style: style(scheme.error),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(l.exitConfirmAction),
            ),
          ],
        );
      },
    );
    if (shouldExit == true && context.mounted) {
      SystemNavigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final items = _OrbitItem.buildAll(l: l);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmExit(context);
      },
      child: Scaffold(
        backgroundColor:
            isDark ? const Color(0xFF0E1117) : theme.scaffoldBackgroundColor,
        body: TvKeyHandlerWrapper(
          onPlayPause: () {
            for (final item in items) {
              if (_carouselItemKey(item) == _focusedCarouselRoute &&
                  _focusNodeFor(item).hasFocus) {
                _openItem(context, item);
                break;
              }
            }
          },
          child: SafeArea(
            child: Column(
              children: [
                Expanded(child: _buildOrbitCarousel(items)),
                _PositionDots(count: items.length, position: _currentPage),
                _buildBottomBar(context, items),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _refreshAll() async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    // Un lot déjà en cours (silencieux au lancement) : en lancer un second
    // invaliderait les chargements du premier et les ferait échouer.
    if (isCatalogRefreshRunning(container)) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(l.homeRefreshRunning),
            duration: const Duration(seconds: 2),
          ),
        );
      return;
    }
    final last = ref.read(lastRefreshTimestampProvider);
    // Anti-rafale : une demande explicite n'est ignorée que si la dernière mise
    // à jour est toute récente (15 min), plus pendant 8 h.
    if (isManualRefreshCoolingDown(last)) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(l.dataAlreadyFresh),
            duration: const Duration(seconds: 2),
          ),
        );
      return;
    }

    // Écran de mise à jour (4 icônes + avancement), identique à celui du
    // démarrage et du changement d'abonnement : il invalide et recharge les six
    // sources, puis horodate la mise à jour. Plus de rechargement « caché ».
    final ok = await showRefreshProgress(context);
    if (!mounted) return;
    if (ok == null) return;
    if (!ok) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(l.homeRefreshFailed),
            duration: const Duration(seconds: 4),
          ),
        );
      return;
    }
    final problems = ref.read(refreshStatusProvider).problemSteps;
    if (problems.isNotEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(l.homeRefreshIncomplete(_problemLabel(l, problems))),
            duration: const Duration(seconds: 6),
          ),
        );
    }
  }

  String _problemLabel(AppLocalizations l, Set<StartupStep> problems) =>
      problems.map((step) => refreshStepLabel(l, step)).join(', ');

  /// Garde-fou de démarrage : si la dernière mise à jour date de plus de
  /// 8 h, on relance la mise à jour en silence, sans fenêtre de
  /// chargement. Le bouton « Mettre à jour » garde, lui, l'écran d'avancement.
  ///
  /// Le démarrage rapide (profil restauré → `/home`) court-circuite l'écran de
  /// démarrage : sans ce garde-fou, le bandeau « à jour depuis » restait figé
  /// sur une valeur ancienne (observé : 98 h) et les sections ne se rechargeaient
  /// jamais au lancement.
  Future<void> _autoRefreshIfStale() async {
    if (_autoRefreshing) return;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if ((lifecycle != null && lifecycle != AppLifecycleState.resumed) ||
        _router?.routeInformationProvider.value.uri.path != '/home' ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    if (ref.read(startupRefreshAttemptProvider.notifier).consume()) return;
    final last = ref.read(lastRefreshTimestampProvider);
    if (isSubscriptionRefreshFresh(last)) {
      return;
    }
    final quickStart = ref.read(quickStartProvider);
    final delay = HomeScreen.startupRefreshDelay;
    final sinceLaunch = DateTime.now().difference(_launchedAt!);
    if (quickStart && sinceLaunch < delay) {
      _startupRefreshTimer?.cancel();
      _startupRefreshTimer = Timer(delay - sinceLaunch, () {
        if (mounted) _autoRefreshIfStale();
      });
      return;
    }
    // Un retour depuis une section ramène sur /home (nouvel état de l'écran) :
    // sans délai porté par le conteneur, un échec (horodatage non mis à jour)
    // relançait le lot à chaque appui sur Retour.
    final retry = ref.read(silentRefreshRetryProvider.notifier);
    if (retry.isDeferred) return;
    retry.deferBy(const Duration(minutes: 5));
    _autoRefreshing = true;
    final subscriptionId = ref.read(activeSubscriptionProvider)?.id;
    try {
      if (!mounted) return;
      // Indépendante de l'écran d'accueil : quitter /home (navigation go)
      // ne doit pas interrompre la mise à jour en cours.
      final container = ProviderScope.containerOf(context, listen: false);
      final startedAt = DateTime.now();
      final responded = await runSilentRefresh(
        container: container,
        isMounted: () {
          try {
            return container.read(activeSubscriptionProvider)?.id ==
                subscriptionId;
          } on StateError {
            // Conteneur déjà détruit (fermeture de l'app) : on s'arrête.
            return false;
          }
        },
      );
      try {
        final stamped = container.read(lastRefreshTimestampProvider);
        if (stamped == null || stamped.isBefore(startedAt)) {
          // Lot incomplet : pas de nouvelle tentative automatique avant 30 min
          // (le bouton ↻ reste disponible) pour ne pas retélécharger en boucle.
          container
              .read(silentRefreshRetryProvider.notifier)
              .deferBy(const Duration(minutes: 30));
        }
      } on StateError {
        return;
      }
      if (!mounted ||
          ref.read(activeSubscriptionProvider)?.id != subscriptionId) {
        return;
      }
      _pendingRefreshSubscriptionId = subscriptionId;
      final l = AppLocalizations.of(context);
      final problems = ref.read(refreshStatusProvider).problemSteps;
      _pendingRefreshMessage = problems.isNotEmpty
          ? l.homeRefreshIncomplete(_problemLabel(l, problems))
          : responded
              ? l.homeRefreshDone
              : l.homeRefreshEmpty;
      _showPendingRefreshMessage();
    } finally {
      _autoRefreshing = false;
    }
  }

  Widget _buildOrbitCarousel(List<_OrbitItem> items) {
    return Focus(
      canRequestFocus: false,
      onKeyEvent: (_, event) => _handleCarouselKey(items, event),
      child: PageView.builder(
        controller: _pageController,
        itemCount: items.length,
        itemBuilder: (context, index) {
          final rel = index - _currentPage;
          final scale = (1 - (rel.abs() * 0.22)).clamp(0.68, 1.0);
          final opacity = (1 - (rel.abs() * 0.35)).clamp(0.25, 1.0);
          final rotationY = (rel * 0.45).clamp(-0.7, 0.7);
          final transform = Matrix4.identity()
            ..setEntry(3, 2, 0.0018)
            ..rotateY(rotationY)
            ..scaleByDouble(scale, scale, scale, 1.0);
          final focused = rel.abs() < 0.4;
          final item = items[index];
          return Transform(
            transform: transform,
            alignment: Alignment.center,
            child: Opacity(
              opacity: opacity,
              child: TvFocus(
                key: ValueKey(_carouselItemKey(item)),
                focusNode: _focusNodeFor(item),
                enableTvEffects: false,
                autofocus: index == _currentPage.round().clamp(0, items.length - 1),
                onFocusChange: (hasFocus) {
                  if (hasFocus) {
                    _focusedCarouselRoute = _carouselItemKey(item);
                    _memory.index = index;
                  }
                  if (mounted) setState(() {});
                },
                onActivate: () => _openItem(context, item),
                child: _buildCard(item, focused, _focusNodeFor(item).hasFocus),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildCard(_OrbitItem item, bool focused, bool hasFocus) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final theme = Theme.of(context);
        final isDark = theme.brightness == Brightness.dark;
        final scheme = theme.colorScheme;
        final accent = isDark ? item.color : _lightAccent(item.color);
        final size = constraints.biggest.shortestSide.clamp(0.0, 290.0);
        return Center(
          child: GestureDetector(
            onTap: () => _openItem(context, item),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: size,
              height: size,
              padding: EdgeInsets.all(size * 0.1),
              decoration: BoxDecoration(
                color: isDark
                    ? (focused
                        ? const Color(0xFF1E222D)
                        : const Color(0xFF141720))
                    : (focused
                        ? scheme.surfaceContainerHighest
                        : scheme.surfaceContainerLow),
                shape: BoxShape.circle,
                border: Border.all(
                  color: focused
                      ? accent
                      : (isDark ? Colors.white10 : scheme.outlineVariant),
                  width: focused ? 2.5 : 1,
                ),
                boxShadow: hasFocus
                    ? [
                        BoxShadow(
                          color: item.color.withValues(alpha: 0.35),
                          blurRadius: 25,
                          spreadRadius: 2,
                        ),
                      ]
                    : [],
              ),
              child: Stack(
                children: [
                  Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          padding: EdgeInsets.all(size * 0.045),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.15),
                            shape: BoxShape.circle,
                          ),
                          child:
                              Icon(item.icon, size: size * 0.2, color: accent),
                        ),
                        SizedBox(height: size * 0.045),
                        Text(
                          item.title,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: (size * 0.075).clamp(12.0, 22.0),
                            fontWeight: FontWeight.bold,
                            color: isDark ? Colors.white : scheme.onSurface,
                          ),
                        ),
                        SizedBox(height: size * 0.025),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Text(
                            item.subtitle,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: (size * 0.05).clamp(13.0, 15.0),
                              color: isDark
                                  ? Colors.white.withValues(alpha: 0.7)
                                  : scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!item.hasRoute)
                    Positioned(
                      top: 0,
                      right: 0,
                      child: Container(
                        decoration: BoxDecoration(
                          color: item.color.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                              color: item.color.withValues(alpha: 0.3),),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4,),
                          child: Text(
                            AppLocalizations.of(context).comingSoon,
                            style: TextStyle(
                              color: isDark
                                  ? Colors.white70
                                  : scheme.onSurfaceVariant,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (item.route == '/favorites')
                    Positioned(
                      top: 0,
                      left: 0,
                      child: Consumer(
                        builder: (context, ref, _) {
                          final count = ref.watch(favoritesProvider).length;
                          if (count == 0) return const SizedBox.shrink();
                          return Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: item.color,
                              borderRadius: BorderRadius.circular(999),
                              boxShadow: [
                                BoxShadow(
                                  color: item.color.withValues(alpha: 0.5),
                                  blurRadius: 12,
                                ),
                              ],
                            ),
                            child: Text(
                              '$count',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  void _openItem(BuildContext context, _OrbitItem item) {
    final l = AppLocalizations.of(context);
    if (item.route != null) {
      context.go(item.route!);
      return;
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(l.comingSoon),
          duration: const Duration(milliseconds: 1600),
        ),
      );
  }

  Widget _buildBottomBar(BuildContext context, List<_OrbitItem> items) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final bar = Row(
      textDirection: TextDirection.ltr,
      children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                const HomeClock(),
                const SizedBox(width: 10),
                _SubStatusChip(
                  focusNode: _subscriptionFocus,
                  onOpenSubscriptions: () => context.go('/subscriptions'),
                ),
                const SizedBox(width: 10),
                _UpdateButton(
                  focusNode: _bottomBarFocus,
                  tooltip: l.updateAllData,
                  onPressed: _refreshAll,
                ),
                const SizedBox(width: 8),
                const _LastRefreshLabel(),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        _ProfileShortcut(focusNode: _profileFocus),
        const SizedBox(width: 8),
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            _SettingsShortcut(
              focusNode: _settingsFocus,
              onPressed: () => context.go('/settings'),
            ),
            const SizedBox(height: 2),
            const AppVersionLabel(),
          ],
        ),
      ],
    );
    return Container(
      height: 72,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: isDark
            ? const Color(0xFF12151E)
            : theme.colorScheme.surfaceContainer,
        border: Border(
          top: BorderSide(
            color: isDark
                ? Colors.white.withValues(alpha: 0.08)
                : theme.colorScheme.outlineVariant,
          ),
        ),
      ),
      child: Focus(
        canRequestFocus: false,
        onKeyEvent: (_, event) {
          if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
            return KeyEventResult.ignored;
          }
          final key = event.logicalKey;
          if (key == LogicalKeyboardKey.arrowUp ||
              key == LogicalKeyboardKey.arrowLeft ||
              key == LogicalKeyboardKey.arrowRight) {
            ref.read(tvModeNotifierProvider).enable();
          }
          if (key == LogicalKeyboardKey.arrowUp) {
            var index = items.indexWhere(
              (item) => _carouselItemKey(item) == _focusedCarouselRoute,
            );
            if (index < 0) {
              index = _currentPage.round().clamp(0, items.length - 1);
            }
            final node = _focusNodeFor(items[index]);
            final generation = ++_focusMoveGeneration;
            if (node.context != null) {
              node.requestFocus();
            } else if (_pageController?.hasClients == true) {
              _pageController!.jumpToPage(index);
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted &&
                    generation == _focusMoveGeneration &&
                    node.context != null) {
                  node.requestFocus();
                }
              });
            }
            return KeyEventResult.handled;
          }
          if (key == LogicalKeyboardKey.arrowDown) {
            return KeyEventResult.handled;
          }
          if (key == LogicalKeyboardKey.arrowLeft ||
              key == LogicalKeyboardKey.arrowRight) {
            final nodes = [
              _subscriptionFocus,
              _bottomBarFocus,
              _profileFocus,
              _settingsFocus,
            ];
            final current = nodes.indexWhere((node) => node.hasFocus);
            if (current >= 0) {
              final next =
                  (current + (key == LogicalKeyboardKey.arrowRight ? 1 : -1))
                      .clamp(0, nodes.length - 1);
              final target = nodes[next];
              target.requestFocus();
              if ((target == _subscriptionFocus || target == _bottomBarFocus) &&
                  target.context != null) {
                Scrollable.ensureVisible(target.context!);
              }
              return KeyEventResult.handled;
            }
          }
          return KeyEventResult.ignored;
        },
        child: bar,
      ),
    );
  }
}

Color _lightAccent(Color color) {
  var hsl = HSLColor.fromColor(color);
  while (hsl.toColor().computeLuminance() > 0.18 && hsl.lightness > 0.05) {
    hsl = hsl.withLightness((hsl.lightness - 0.02).clamp(0.0, 1.0));
  }
  return hsl.toColor();
}
