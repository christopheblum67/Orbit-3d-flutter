part of 'epg_screen.dart';

/// Barre de filtrage par catégorie (groupes de chaînes) au-dessus de la grille.
class _CategoryFilterBar extends StatelessWidget {
  const _CategoryFilterBar({
    required this.categories,
    required this.selected,
    required this.onSelected,
    this.favCount = 0,
    this.recentCount = 0,
  });

  final List<MediaCategory> categories;
  final String? selected;
  final ValueChanged<String?> onSelected;
  final int favCount;
  final int recentCount;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    return Container(
      height: 56,
      color: isDark ? const Color(0xFF0D0E12) : scheme.surface,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          _chip(
            scheme: scheme,
            label: l.favorites,
            count: favCount,
            selected: selected == 'fav',
            onTap: () => onSelected('fav'),
          ),
          _chip(
            scheme: scheme,
            label: l.recentlyWatched,
            count: recentCount,
            selected: selected == 'recent',
            onTap: () => onSelected('recent'),
          ),
          for (final category in categories)
            _chip(
                scheme: scheme,
              label: category.name,
              count: category.count,
              selected: selected == category.id,
              onTap: () => onSelected(category.id),
            ),
        ],
      ),
    );
  }

  Widget _chip({
    required ColorScheme scheme,
    required String label,
    required bool selected,
    required VoidCallback onTap,
    int count = 0,
  }) {
    final isDark = scheme.brightness == Brightness.dark;
    final labelled = count > 0 ? '$label ($count)' : label;
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: Builder(builder: (chipContext) => TvFocus(
        onActivate: onTap,
        onFocusChange: (focused) {
          if (focused) {
            Scrollable.ensureVisible(
              chipContext,
              alignment: 0.5,
              duration: const Duration(milliseconds: 150),
            );
          }
        },
        child: ExcludeFocus(
          child: FilterChip(
          label: Text(labelled),
          selected: selected,
          onSelected: (_) => onTap(),
          backgroundColor:
              isDark ? const Color(0xFF16181E) : scheme.surfaceContainer,
          selectedColor:
              isDark ? const Color(0xFF2D224D) : scheme.primaryContainer,
          checkmarkColor:
              isDark ? const Color(0xFF8B5CF6) : scheme.onPrimaryContainer,
          labelStyle: TextStyle(
            color: isDark
                ? (selected ? const Color(0xFF8B5CF6) : Colors.white70)
                : (selected
                    ? scheme.onPrimaryContainer
                    : scheme.onSurfaceVariant),
            fontWeight: FontWeight.w700,
            fontSize: 12,
          ),
        ),
        ),
      ),),
    );
  }
}
