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
/// téléchargement…) est posé au-dessus du titre.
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
        if (actions != null) ...[
          actions!,
          if (items.isNotEmpty) const SizedBox(height: 8),
        ],
        if (items.isNotEmpty) ...[
          Text(
            title,
            style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final kw in items)
                SizedBox(
                  height: 26,
                  child: Chip(
                    label:
                        Text(kw, maxLines: 1, overflow: TextOverflow.ellipsis),
                    labelStyle: textTheme.labelMedium?.copyWith(
                      fontSize: 12,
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
                    labelPadding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}
