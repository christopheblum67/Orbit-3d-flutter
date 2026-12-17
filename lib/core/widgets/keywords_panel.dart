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
/// répartissent en grille sur la largeur disponible.
class KeywordsPanel extends StatelessWidget {
  const KeywordsPanel({super.key, required this.title, required this.items});

  final String title;
  final List<String> items;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final kw in items)
              Chip(
                label: Text(kw),
                labelStyle: textTheme.labelLarge,
                backgroundColor: scheme.surfaceContainerHighest,
                side: BorderSide.none,
              ),
          ],
        ),
      ],
    );
  }
}
