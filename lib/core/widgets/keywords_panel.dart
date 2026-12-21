import 'package:material_ui/material_ui.dart';

/// Mots-clés d'une fiche, ou à défaut ses genres (liste séparée par des
/// virgules), limités à [limit] puces.
List<String> keywordPanelItems(
  List<String> keywords,
  String genre, {
  int limit = 15,
}) =>
    (keywords.isNotEmpty
            ? keywords
            : genre
                .split(RegExp(r'[,|/]'))
                .map((g) => g.trim())
                .where((g) => g.isNotEmpty)
                .toList())
        .take(limit)
        .toList();

/// Bloc « Mots-clés » / « Genres » : titre + puces à largeur naturelle qui se
/// répartissent en grille sur la largeur disponible. [actions] (favori,
/// téléchargement…) est aligné à droite, sur la même ligne que le titre.
class KeywordsPanel extends StatelessWidget {
  const KeywordsPanel({
    super.key,
    required this.title,
    required this.items,
    this.actions,
  });

  final String title;
  final List<String> items;
  final Widget? actions;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (items.isNotEmpty || actions != null)
          Row(
            children: [
              Expanded(
                child: items.isEmpty
                    ? const SizedBox.shrink()
                    : Text(
                        title,
                        style: textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
              ),
              if (actions != null)
                // Les icônes (favori, téléchargement) sont des IconButton nus :
                // sans cadre dessiné, le focus D-pad y était invisible sur fond
                // noir.
                IconButtonTheme(
                  data: IconButtonThemeData(
                    style: ButtonStyle(
                      shape: const WidgetStatePropertyAll(CircleBorder()),
                      side: WidgetStateProperty.resolveWith(
                        (states) => states.contains(WidgetState.focused)
                            ? BorderSide(color: scheme.primary, width: 3)
                            : null,
                      ),
                      backgroundColor: WidgetStateProperty.resolveWith(
                        (states) => states.contains(WidgetState.focused)
                            ? scheme.primary.withValues(alpha: 0.18)
                            : null,
                      ),
                    ),
                  ),
                  child: actions!,
                ),
            ],
          ),
        if (items.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final kw in items)
                SizedBox(
                  height: 22,
                  child: Chip(
                    label:
                        Text(kw, maxLines: 1, overflow: TextOverflow.ellipsis),
                    labelStyle: textTheme.labelMedium?.copyWith(
                      fontSize: 10,
                      color: scheme.onSurfaceVariant,
                    ),
                    backgroundColor: scheme.surfaceContainerHighest,
                    side: BorderSide.none,
                    // Pastille entièrement arrondie, compacte, pour casser le
                    // côté rectangulaire des fiches.
                    shape: const StadiumBorder(),
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding: EdgeInsets.zero,
                    labelPadding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}
