import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:orbit_3d_flutter/providers/catalog_db_provider.dart';
import 'package:orbit_3d_flutter/core/widgets/home_menu_drawer.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_focus.dart';
import 'package:orbit_3d_flutter/core/widgets/widgets.dart';
import 'package:orbit_3d_flutter/core/navigation/route_meta.dart';
import 'package:orbit_3d_flutter/core/navigation/with_back_handling.dart';
import 'package:orbit_3d_flutter/core/utils/startup_trace.dart';
import 'package:orbit_3d_flutter/features/profile/pin_pad_screen.dart';
import 'package:orbit_3d_flutter/models/subscription.dart';
import 'package:orbit_3d_flutter/models/user_profile.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/providers/profile_data_purger_provider.dart';
import 'package:orbit_3d_flutter/services/user_friendly_error.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';
part 'profile_selection_cards.dart';

/// Sprint 2 — Sélecteur de profil :
/// grille de cartes navigable au d-pad (Focus system), avatar généré
/// (initiale ou image), animation d'entrée en cascade, et carte
/// "+" vers la création de profil (finalisée en S3).
class ProfileSelectionScreen extends ConsumerStatefulWidget {
  const ProfileSelectionScreen({
    super.key,
    this.startupFlow = false,
    this.fromSettings = false,
  });

  final bool startupFlow;
  final bool fromSettings;

  @override
  ConsumerState<ProfileSelectionScreen> createState() =>
      _ProfileSelectionScreenState();
}

class _ProfileSelectionScreenState
    extends ConsumerState<ProfileSelectionScreen> {
  static const int _defaultMaxProfiles = 5;
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final Map<String, FocusNode> _profileFocusNodes = {};
  final FocusNode _addProfileNode = FocusNode(debugLabel: 'Add profile');
  bool _authorizing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => StartupTrace.mark('profiles_first_frame'),
    );
    // Le choix du profil laisse plusieurs secondes : on en profite pour ouvrir
    // (et migrer, après une mise à jour) la base du catalogue, afin que l'accueil
    // ne l'attende pas.
    try {
      unawaited(ref.read(catalogDatabaseProvider).warmUp());
    } catch (_) {
      // Pré-ouverture opportuniste : jamais bloquante.
    }
  }

  @override
  void dispose() {
    for (final node in _profileFocusNodes.values) {
      node.dispose();
    }
    _addProfileNode.dispose();
    super.dispose();
  }

  void _focusProfile(FocusNode node) {
    node.requestFocus();
    final target = node.context;
    if (target != null) {
      Scrollable.ensureVisible(
        target,
        duration: const Duration(milliseconds: 180),
        alignment: 0.5,
      );
    }
  }

  Future<void> _selectProfile(UserProfile profile) async {
    if (!await _authorize(profile) || !mounted) return;
    await _finishSelect(profile);
  }

  Future<bool> _authorize(UserProfile profile) async {
    if (_authorizing) return false;
    if (!profile.hasPin) return true;
    _authorizing = true;
    try {
      return await context.push<bool>(
            '/profile/pin',
            extra: PinPadArgs.verify(profile),
          ) ==
          true;
    } finally {
      _authorizing = false;
    }
  }

  Future<void> _finishSelect(UserProfile profile) async {
    StartupTrace.mark('profile_selected');
    final refreshed = profile.copyWith(lastActiveAt: DateTime.now());
    ref.read(currentProfileProvider.notifier).setUserProfile(refreshed);
    ref.read(profileTypeProvider.notifier).loadFromProfile(refreshed);
    final storage = ref.read(storageServiceProvider);
    await storage.saveProfile(refreshed);
    await storage.setSetting('last_profile_id', profile.id);
    // Deux écritures disque : l'utilisateur a pu revenir en arrière entre-temps.
    // `ref.invalidate` était appelé une ligne AVANT la garde.
    if (!mounted) return;
    ref.invalidate(profilesProvider);

    // Small delay to ensure profile state is propagated before navigation
    await Future.delayed(const Duration(milliseconds: 50));
    if (!mounted) return;

    if (widget.startupFlow) {
      context.go('/startup?phase=remaining');
      return;
    } else {
      // Refresh validity for normal profile switches outside the startup flow.
      final activeSub = ref.read(activeSubscriptionProvider);
      if (activeSub != null && activeSub.type == SubscriptionType.xtream) {
        final api = ref.read(apiServiceProvider);
        if (!mounted) return;
        await ref.read(subscriptionsProvider.notifier).refreshValidity(
              activeSub.id,
              api: api,
            );
        if (!mounted) return;
      }
    }

    // `go` (et non pushReplacement) : réinitialise proprement la pile vers le
    // shell. `pushReplacement` provoque un « pop » de la route courante que le
    // PopScope(canPop:false) de WithBackHandling peut bloquer → écran gris.
    context.go('/home');
  }

  void _openCreate(int current, int max) {
    if (current >= max) {
      final l = AppLocalizations.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l.maxProfilesReached(max)),
        ),
      );
      return;
    }
    context.push(
      widget.fromSettings ? '/profile/create?from=settings' : '/profile/create',
    );
  }

  Future<void> _openEdit(UserProfile profile) async {
    if (!await _authorize(profile) || !mounted) return;
    await context.push(
      '/profile/edit/${profile.id}${widget.fromSettings ? '?from=settings' : ''}',
    );
  }

  Future<void> _openDelete(UserProfile profile) async {
    final l = AppLocalizations.of(context);
    final profiles = ref.read(profilesProvider).value ?? const [];
    if (profiles.length <= 1) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l.profileMustKeepOne),
        ),
      );
      return;
    }
    if (!await _authorize(profile) || !mounted) return;
    final storage = ref.read(storageServiceProvider);
    final purger = ref.read(profileDataPurgerProvider);
    final currentProfile = ref.read(currentProfileProvider.notifier);
    final profileType = ref.read(profileTypeProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);
    var deleting = false;
    Future<void> deleteProfile(BuildContext dialogContext) async {
      if (deleting) return;
      deleting = true;
      Navigator.of(dialogContext).pop();
      try {
        await storage.deleteProfile(profile.id);
        if (profile.id == storage.getSetting('last_profile_id')) {
          await storage.setSetting('last_profile_id', null);
        }
        if (ref.read(currentProfileProvider)?.id == profile.id) {
          currentProfile.setUserProfile(null);
          profileType.clear();
        }
        // Nettoyage best-effort : le profil est déjà supprimé, un reste de
        // données ne doit pas faire échouer l'opération.
        await purger.purge(profile.id);
      } catch (error) {
        messenger.showSnackBar(
          SnackBar(content: Text(userFriendlyError(error))),
        );
      }
      if (mounted) ref.invalidate(profilesProvider);
    }

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(l.deleteProfileConfirm),
          content: Text(l.profileDeleteBody(profile.firstName)),
          actions: [
            TvFocus(
              autofocus: true,
              onActivate: () => Navigator.of(dialogContext).pop(),
              child: ExcludeFocus(
                child: FilledButton.tonal(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: Text(l.cancel),
                ),
              ),
            ),
            TvFocus(
              onActivate: () => deleteProfile(dialogContext),
              child: ExcludeFocus(
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: Theme.of(context).colorScheme.error,
                  ),
                  onPressed: () => deleteProfile(dialogContext),
                  child: Text(l.profileDelete),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  int _maxFor(List<UserProfile> profiles) {
    return profiles.isEmpty
        ? _defaultMaxProfiles
        : profiles.first.maxProfilesAllowed;
  }

  Widget _buildHeader(int current, int max) {
    final l = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final tvMode = ref.watch(tvModeNotifierProvider);
    Widget menuButton() => IconButton(
          icon: const Icon(Icons.menu_rounded),
          onPressed: () => _scaffoldKey.currentState?.openEndDrawer(),
          tooltip: MaterialLocalizations.of(context).openAppDrawerTooltip,
        );
    return ListenableBuilder(
      listenable: tvMode,
      builder: (context, _) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
        child: Stack(
          children: [
            Column(
              children: [
                Row(
                  children: [
                    if (!tvMode.enabled) ...[
                      menuButton(),
                      const SizedBox(width: 4),
                    ],
                    if (context.canPop()) ...[
                      IconButton(
                        icon: const Icon(Icons.arrow_back_rounded),
                        onPressed: () => context.pop(),
                        tooltip: l.profileBack,
                      ),
                      const SizedBox(width: 4),
                    ],
                    const Spacer(),
                    ProfilesCountBadge(current: current, max: max),
                  ],
                ),
                Text(
                  l.profileSelectToContinue,
                  textAlign: TextAlign.center,
                  style: textTheme.bodyLarge?.copyWith(
                    color: Theme.of(context).colorScheme.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            if (tvMode.enabled)
              Positioned(
                left: 0,
                top: 0,
                child: IgnorePointer(
                  child: Opacity(
                    opacity: 0,
                    alwaysIncludeSemantics: true,
                    child: menuButton(),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildProfileGrid(List<UserProfile> profiles, int maxProfiles) {
    final currentProfile = ref.watch(currentProfileProvider);
    final activeProfileIndex =
        profiles.indexWhere((profile) => profile.id == currentProfile?.id);
    final nodes = [
      for (final profile in profiles)
        _profileFocusNodes.putIfAbsent(
          profile.id,
          () => FocusNode(debugLabel: 'Profile card'),
        ),
      _addProfileNode,
    ];
    return Center(
      child: ListView.builder(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
        scrollDirection: Axis.horizontal,
        itemCount: profiles.length + 1,
        itemBuilder: (context, index) {
          final isAddCard = index == profiles.length;
          if (isAddCard) {
            return Padding(
              padding: const EdgeInsets.only(right: 28),
              child: SizedBox(
                width: 150,
                child: _AddProfileCard(
                  index: index,
                  autofocus: false,
                  focusNode: _addProfileNode,
                  onMoveLeft:
                      index > 0 ? () => _focusProfile(nodes[index - 1]) : null,
                  onTap: () => _openCreate(profiles.length, maxProfiles),
                ),
              ),
            );
          }
          final profile = profiles[index];
          return Padding(
            padding: const EdgeInsets.only(right: 28),
            child: SizedBox(
              width: 150,
              child: _ProfileCard(
                key: ValueKey(profile.id),
                profile: profile,
                index: index,
                autofocus:
                    index == (activeProfileIndex >= 0 ? activeProfileIndex : 0),
                focusNode: nodes[index],
                onMoveLeft:
                    index > 0 ? () => _focusProfile(nodes[index - 1]) : null,
                onMoveRight: () => _focusProfile(nodes[index + 1]),
                onSelect: () => _selectProfile(profile),
                onEdit: () => _openEdit(profile),
                onDelete: () => _openDelete(profile),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildEmptyState() {
    final l = AppLocalizations.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            EmptyState(
              icon: Icons.manage_accounts_rounded,
              title: l.noProfilesYet,
              message: l.profileCreateToWatch,
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: 150,
              height: 200,
              child: _AddProfileCard(
                index: 0,
                autofocus: true,
                focusNode: _addProfileNode,
                onTap: () => _openCreate(0, _defaultMaxProfiles),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFooter() {
    final scheme = Theme.of(context).colorScheme;
    final l = AppLocalizations.of(context);
    final tvMode = ref.watch(tvModeNotifierProvider);
    return Padding(
      padding: const EdgeInsets.only(bottom: 18, top: 6),
      child: ListenableBuilder(
        listenable: tvMode,
        builder: (context, _) => Text(
          tvMode.enabled ? l.profileNavigationHelpTv : l.profileNavigationHelp,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final profilesAsync = ref.watch(profilesProvider);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.contextMenu): () {
          final scaffold = _scaffoldKey.currentState;
          if (scaffold == null) return;
          if (scaffold.isEndDrawerOpen) {
            scaffold.closeEndDrawer();
          } else {
            scaffold.openEndDrawer();
          }
        },
      },
      child: WithBackHandling(
        meta: const RouteMeta.popOrFallback('/home'),
        child: Scaffold(
          key: _scaffoldKey,
          endDrawer: const HomeMenuDrawer(),
          appBar: AppBar(
            leading: GoRouter.of(context).canPop()
                ? IconButton(
                    icon: const Icon(Icons.arrow_back_rounded),
                    tooltip: l.profileBack,
                    onPressed: () => GoRouter.of(context).pop(),
                  )
                : null,
            title: const SizedBox.shrink(),
          ),
          body: SafeArea(
            child: profilesAsync.when(
              loading: () =>
                  const Center(child: OrbitDelayedLoadingIndicator()),
              error: (error, _) => EmptyState(
                icon: Icons.cloud_off_rounded,
                title: l.failedToLoadProfiles,
                message: '$error',
                action: FilledButton.icon(
                  icon: const Icon(Icons.refresh),
                  label: Text(l.retry),
                  onPressed: () => ref.invalidate(profilesProvider),
                ),
              ),
              data: (profiles) {
                final maxProfiles = _maxFor(profiles);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildHeader(profiles.length, maxProfiles),
                    Expanded(
                      child: profiles.isEmpty
                          ? _buildEmptyState()
                          : _buildProfileGrid(profiles, maxProfiles),
                    ),
                    _buildFooter(),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
