import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:orbit_3d_flutter/core/constants/app_constants.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_focus.dart';
import 'package:orbit_3d_flutter/core/widgets/widgets.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';

/// Drawer applicatif réutilisable (« chevalet » ☰) : menu de sous-navigation
/// organisé en sections Continuer / Découvrir / Mes contenus / Configuration.
///
/// Présent sur toutes les pages applicatives (hormis les médias de diffusion).
class HomeMenuDrawer extends ConsumerStatefulWidget {
  const HomeMenuDrawer({super.key});

  @override
  HomeMenuDrawerState createState() => HomeMenuDrawerState();
}

class HomeMenuDrawerState extends ConsumerState<HomeMenuDrawer> {
  final FocusNode _initialFocusNode =
      FocusNode(debugLabel: 'Home menu first destination');

  void requestInitialFocus() {
    if (mounted) _initialFocusNode.requestFocus();
  }

  @override
  void dispose() {
    _initialFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final profile = ref.watch(currentProfileProvider);
    final sections = <_MenuSection>[
      _MenuSection(
        header: l.menuContinue,
        items: [
          _MenuEntry(
            icon: Icons.home_rounded,
            label: l.menuHome,
            route: '/home',
          ),
          _MenuEntry(
            icon: Icons.live_tv,
            label: l.liveTv,
            route: '/live',
          ),
          _MenuEntry(icon: Icons.tv, label: l.series, route: '/series'),
          _MenuEntry(icon: Icons.movie, label: l.films, route: '/vod'),
        ],
      ),
      _MenuSection(
        header: l.menuDiscover,
        items: [
          _MenuEntry(
            icon: Icons.search,
            label: l.menuSearch,
            route: '/search',
          ),
          _MenuEntry(
            icon: Icons.calendar_today,
            label: l.epgGrille,
            route: '/epg',
          ),
          _MenuEntry(
            icon: Icons.recommend,
            label: l.forYouMatchmaking,
            route: '/matchmaking',
            color: scheme.primary,
          ),
          _MenuEntry(
            icon: Icons.replay_circle_filled,
            label: l.replay,
            route: '/replay',
          ),
        ],
      ),
      _MenuSection(
        header: l.myContent,
        items: [
          // Une seule entrée pour les deux listes. Elles sont sur le même
          // écran, en onglets : deux entrées qui ouvrent le même écran sur deux
          // onglets différents n'aidaient pas à choisir.
          _MenuEntry(
            icon: Icons.favorite,
            label: l.favoritesAndDownloads,
            route: '/favorites',
          ),
          _MenuEntry(
            icon: Icons.history,
            label: l.history,
            route: '/history',
          ),
          _MenuEntry(
            icon: Icons.person_outline,
            label: profile?.firstName == null
                ? l.menuProfile
                : '${l.menuProfile} : ${profile!.firstName}',
            route: '/profiles',
          ),
        ],
      ),
      _MenuSection(
        header: l.settingsTitle,
        items: [
          _MenuEntry(
            icon: Icons.dns_outlined,
            label: l.menuSubscriptions,
            route: '/subscriptions',
          ),
          _MenuEntry(
            icon: Icons.settings,
            label: l.settings,
            route: '/settings',
          ),
        ],
      ),
    ];

    return Drawer(
      child: FocusTraversalGroup(
        policy: ReadingOrderTraversalPolicy(),
        child: TvSafeArea(
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              DrawerHeader(
                decoration: BoxDecoration(color: scheme.primaryContainer),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    const OrbitLogoIcon(size: 40),
                    const SizedBox(height: 8),
                    Text(
                      AppConstants.appName,
                      style:
                          Theme.of(context).textTheme.headlineSmall?.copyWith(
                                color: scheme.onPrimaryContainer,
                                fontWeight: FontWeight.w800,
                              ),
                    ),
                    Text(
                      l.menuSelect,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: scheme.onPrimaryContainer
                                .withValues(alpha: 0.8),
                          ),
                    ),
                  ],
                ),
              ),
              for (final section in sections) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
                  child: Text(
                    section.header,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          color: scheme.primary,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.4,
                        ),
                  ),
                ),
                for (final item in section.items)
                  _MenuTile(
                    item: item,
                    focusNode: item.route == '/home' ? _initialFocusNode : null,
                  ),
              ],
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }
}

class _MenuSection {
  const _MenuSection({required this.header, required this.items});

  final String header;
  final List<_MenuEntry> items;
}

class _MenuEntry {
  const _MenuEntry({
    required this.icon,
    required this.label,
    required this.route,
    this.color,
  });

  final IconData icon;
  final String label;
  final String route;
  final Color? color;
}

class _MenuTile extends StatelessWidget {
  const _MenuTile({required this.item, this.focusNode});

  final _MenuEntry item;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final location = GoRouterState.of(context).uri.path;
    final selected = location.startsWith(item.route);
    void navigate() {
      Navigator.of(context).pop();
      context.go(item.route);
    }

    return TvFocus(
      focusNode: focusNode,
      onActivate: navigate,
      child: ExcludeFocus(
        child: ListTile(
          leading: Icon(item.icon, color: item.color ?? scheme.primary),
          title: Text(
            item.label,
            style: TextStyle(
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? scheme.primary : scheme.onSurface,
            ),
          ),
          selected: selected,
          selectedTileColor: scheme.primaryContainer.withValues(alpha: 0.4),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          onTap: navigate,
        ),
      ),
    );
  }
}
