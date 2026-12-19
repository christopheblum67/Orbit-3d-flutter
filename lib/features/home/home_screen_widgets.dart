part of 'home_screen.dart';

class _SubStatusChip extends ConsumerWidget {
  const _SubStatusChip({
    required this.onOpenSubscriptions,
    required this.focusNode,
  });

  final VoidCallback onOpenSubscriptions;
  final FocusNode focusNode;

  static String _validityText(Subscription sub, AppLocalizations l) {
    final days = sub.daysUntilExpiry;
    if (days == null) return l.subscriptionNoLimit;
    if (days < 0) return l.subscriptionExpired;
    if (days == 0) return l.subscriptionExpiresToday;
    return l.subscriptionDaysLeft(days);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sub = ref.watch(activeSubscriptionProvider);
    final scheme = Theme.of(context).colorScheme;
    final name = sub?.name ?? '';
    final validity =
        sub == null ? '' : _validityText(sub, AppLocalizations.of(context));
    if (name.isEmpty) {
      return _NoSubscriptionChip(
        focusNode: focusNode,
        onTap: onOpenSubscriptions,
      );
    }
    return TvFocus(
      focusNode: focusNode,
      onActivate: onOpenSubscriptions,
      child: GestureDetector(
        onTap: onOpenSubscriptions,
        child: Tooltip(
          message: AppLocalizations.of(context).homeChangeSubscription,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: scheme.primaryContainer.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: scheme.primary.withValues(alpha: 0.4),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: TextStyle(
                    color: scheme.primary,
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                if (validity.isNotEmpty)
                  Text(
                    validity,
                    style: TextStyle(
                      color: scheme.primary.withValues(alpha: 0.85),
                      fontSize: 13,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NoSubscriptionChip extends StatelessWidget {
  const _NoSubscriptionChip({required this.onTap, required this.focusNode});

  final VoidCallback onTap;
  final FocusNode focusNode;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return TvFocus(
      focusNode: focusNode,
      onActivate: onTap,
      child: GestureDetector(
        onTap: onTap,
        child: Tooltip(
          message: AppLocalizations.of(context).homeAddOrChangeSubscription,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: scheme.secondaryContainer.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.credit_card_rounded,
                  color: Colors.amberAccent,
                  size: 16,
                ),
                const SizedBox(width: 6),
                Text(
                  AppLocalizations.of(context).homeNoSubscription,
                  style: TextStyle(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.7)
                        : scheme.onSurfaceVariant,
                    fontSize: 15,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ProfileShortcut extends ConsumerWidget {
  const _ProfileShortcut({required this.focusNode});

  final FocusNode focusNode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final profile = ref.watch(currentProfileProvider);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final label = profile?.firstName.trim();
    final displayName = label == null || label.isEmpty ? l.menuProfile : label;
    return TvFocus(
      focusNode: focusNode,
      onActivate: () => context.go('/profiles'),
      child: Semantics(
        button: true,
        label: label == null || label.isEmpty
            ? l.chooseProfile
            : '${l.menuProfile} $label',
        child: GestureDetector(
          onTap: () => context.go('/profiles'),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 180),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: isDark
                  ? const Color(0xFF1E222D)
                  : theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color:
                    isDark ? Colors.white12 : theme.colorScheme.outlineVariant,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (profile != null)
                  ProfileAvatar(profile: profile, size: 30)
                else
                  Icon(
                    Icons.person_outline,
                    color: isDark
                        ? const Color(0xFF00CFE8)
                        : _lightAccent(const Color(0xFF00CFE8)),
                    size: 30,
                  ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color:
                          isDark ? Colors.white : theme.colorScheme.onSurface,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SettingsShortcut extends StatelessWidget {
  const _SettingsShortcut({required this.onPressed, required this.focusNode});

  final VoidCallback onPressed;
  final FocusNode focusNode;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFF00CFE8)
        : _lightAccent(const Color(0xFF00CFE8));
    return TvFocus(
      focusNode: focusNode,
      onActivate: onPressed,
      child: GestureDetector(
        onTap: onPressed,
        child: Tooltip(
          message: AppLocalizations.of(context).settings,
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: accent.withValues(alpha: 0.4),
              ),
            ),
            child: Icon(
              Icons.settings_outlined,
              size: 20,
              color: accent,
            ),
          ),
        ),
      ),
    );
  }
}

/// Catégories rafraîchissables depuis l'accueil.
enum _RefreshCategory { live, series, vod, replay, epg }

class _OrbitItem {
  final String title;
  final IconData icon;
  final Color color;
  final String subtitle;
  final String? route;
  final _RefreshCategory? refreshCategory;

  const _OrbitItem({
    required this.title,
    required this.icon,
    required this.color,
    required this.subtitle,
    this.route,
    this.refreshCategory,
  });

  bool get hasRoute => route != null;

  static List<_OrbitItem> buildAll({
    required bool multiTvEnabled,
    required AppLocalizations l,
  }) {
    return [
      _OrbitItem(
        title: l.tvChannels,
        icon: Icons.tv_rounded,
        color: const Color(0xFF00CFE8),
        subtitle: l.liveChannelsAndZapping,
        route: '/live',
        refreshCategory: _RefreshCategory.live,
      ),
      _OrbitItem(
        title: l.films,
        icon: Icons.movie_outlined,
        color: const Color(0xFF8A72FF),
        subtitle: l.newAnd4K,
        route: '/vod',
        refreshCategory: _RefreshCategory.vod,
      ),
      _OrbitItem(
        title: l.series,
        icon: Icons.video_library_rounded,
        color: const Color(0xFFB388FF),
        subtitle: l.seasonsAndEpisodes,
        route: '/series',
        refreshCategory: _RefreshCategory.series,
      ),
      _OrbitItem(
        title: 'EPG',
        icon: Icons.calendar_month_rounded,
        color: const Color(0xFF00CFE8),
        subtitle: l.programGrid,
        route: '/epg',
        refreshCategory: _RefreshCategory.epg,
      ),
      _OrbitItem(
        title: l.favoritesAndDownloads,
        icon: Icons.favorite_rounded,
        color: const Color(0xFFFF6FA8),
        subtitle: l.yourChannelsAndContent,
        route: '/favorites',
      ),
      _OrbitItem(
        title: l.matchmaking,
        icon: Icons.auto_awesome,
        color: const Color(0xFFFF3D3D),
        subtitle: l.forYouAndDuo,
        route: '/matchmaking',
      ),
      _OrbitItem(
        title: l.replay,
        icon: Icons.replay_rounded,
        color: const Color(0xFFFFB300),
        subtitle: l.catchUpTv,
        route: '/replay',
        refreshCategory: _RefreshCategory.replay,
      ),
      if (multiTvEnabled)
        _OrbitItem(
          title: l.multiScreen,
          icon: Icons.grid_view_rounded,
          color: const Color(0xFF26A69A),
          subtitle: l.homeMultiStream,
          route: '/multivideo',
        ),
      _OrbitItem(
        title: 'Radio',
        icon: Icons.radio_rounded,
        color: const Color(0xFFEF6C00),
        subtitle: l.homeRadioStations,
        route: '/radio',
      ),
    ];
  }
}

/// Pastilles de position du carrousel : indiquent « où l'on en est » sur les
/// 8-9 tuiles sans ajouter de focus.
class _PositionDots extends StatelessWidget {
  const _PositionDots({required this.count, required this.position});

  final int count;
  final double position;

  @override
  Widget build(BuildContext context) {
    if (count < 2) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final current = position.round().clamp(0, count - 1);
    return Semantics(
      label: AppLocalizations.of(context)
          .homePositionLabel(current + 1, count),
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          textDirection: TextDirection.ltr,
          children: [
            for (var i = 0; i < count; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                margin: const EdgeInsets.symmetric(horizontal: 4),
                width: i == current ? 22 : 8,
                height: 8,
                decoration: BoxDecoration(
                  color: i == current
                      ? scheme.primary
                      : scheme.onSurface.withValues(alpha: 0.28),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _UpdateButton extends StatelessWidget {
  const _UpdateButton({
    required this.onPressed,
    required this.focusNode,
    required this.tooltip,
  });

  final VoidCallback onPressed;
  final FocusNode focusNode;
  final String tooltip;

  /// Teinte et icône fixes : aucun appelant ne les surchargait, les paramètres
  /// ne servaient donc à rien et le.style était mort.
  static const Color _tint = Color(0xFF00CFE8);
  static const IconData _glyph = Icons.refresh_rounded;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).brightness == Brightness.dark
        ? _tint
        : _lightAccent(_tint);
    return TvFocus(
      focusNode: focusNode,
      onActivate: onPressed,
      child: GestureDetector(
        onTap: onPressed,
        child: Tooltip(
          message: tooltip,
          child: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: accent.withValues(alpha: 0.4)),
            ),
            child: Icon(_glyph, size: 18, color: accent),
          ),
        ),
      ),
    );
  }
}

class _LastRefreshLabel extends ConsumerStatefulWidget {
  const _LastRefreshLabel();

  @override
  ConsumerState<_LastRefreshLabel> createState() => _LastRefreshLabelState();
}

class _LastRefreshLabelState extends ConsumerState<_LastRefreshLabel> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final last = ref.watch(lastRefreshTimestampProvider);
    final status = ref.watch(refreshStatusProvider);
    final age = last == null ? null : DateTime.now().difference(last);
    final l = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final stale =
        age != null && !age.isNegative && age >= staleDataWarningAge;
    // Garde-fou : aucune mise à jour n'a rafraîchi les données (lot en échec ou
    // dernier succès trop ancien) ; la mise à jour en cours reste neutre.
    final warning = !status.running && (status.hasProblem || stale);
    final String text;
    if (status.running) {
      text = l.homeRefreshRunning;
    } else if (status.hasProblem) {
      text = l.homeRefreshIncomplete(
        status.problemSteps.map((step) => refreshStepLabel(l, step)).join(', '),
      );
    } else if (stale) {
      text = l.homeRefreshStale(age.inHours);
    } else if (age == null || age.isNegative) {
      text = l.homeRefreshUnknown;
    } else {
      text = l.homeRefreshMinutes(age.inMinutes);
    }
    final warningColor =
        isDark ? const Color(0xFFFFB74D) : const Color(0xFFB45309);
    final label = Text(
      text,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: warning
            ? warningColor
            : isDark
                ? Colors.white70
                : Theme.of(context).colorScheme.onSurfaceVariant,
        fontSize: 13,
        fontWeight: warning ? FontWeight.w600 : null,
      ),
    );
    if (!warning) return label;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 440),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.warning_amber_rounded, size: 20, color: warningColor),
          const SizedBox(width: 6),
          Flexible(child: label),
        ],
      ),
    );
  }
}
