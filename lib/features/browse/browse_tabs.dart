part of 'browse_screen.dart';

/// Barre d'onglets Films / Séries / Classements, navigable au D-pad (◀▶).
class _BrowseTabBar extends StatelessWidget {
  const _BrowseTabBar({
    required this.selected,
    required this.onSelected,
    required this.colors,
  });

  final _BrowseTab selected;
  final ValueChanged<_BrowseTab> onSelected;
  final ColorScheme colors;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final tabs = [
      (id: _BrowseTab.films, label: l.films, icon: Icons.movie_outlined),
      (id: _BrowseTab.series, label: l.series, icon: Icons.tv),
      (
        id: _BrowseTab.rankings,
        label: l.browseRankings,
        icon: Icons.leaderboard
      ),
    ];
    return Container(
      color: colors.surfaceContainerLow,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: FocusTraversalGroup(
        policy: ReadingOrderTraversalPolicy(),
        child: Row(
          children: [
            for (final tab in tabs) ...[
              Expanded(
                child: TvFocus(
                  autofocus: tab.id == selected,
                  onActivate: () => onSelected(tab.id),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onSelected(tab.id),
                    child: _BrowseTabPill(
                      label: tab.label,
                      icon: tab.icon,
                      selected: tab.id == selected,
                      color: colors.primary,
                    ),
                  ),
                ),
              ),
              if (tab.id != tabs.last.id) const SizedBox(width: 8),
            ],
          ],
        ),
      ),
    );
  }
}

class _BrowseTabPill extends StatelessWidget {
  const _BrowseTabPill({
    required this.label,
    required this.icon,
    required this.selected,
    required this.color,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      decoration: BoxDecoration(
        color: selected ? color.withValues(alpha: 0.2) : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color:
              selected ? color : scheme.outlineVariant.withValues(alpha: 0.5),
          width: selected ? 2 : 1,
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            icon,
            size: 20,
            color: selected ? color : scheme.onSurfaceVariant,
          ),
          const SizedBox(width: 8),
          Text(
            label,
            style: TextStyle(
              color: selected ? color : scheme.onSurfaceVariant,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              fontSize: 15,
            ),
          ),
        ],
      ),
    );
  }
}
