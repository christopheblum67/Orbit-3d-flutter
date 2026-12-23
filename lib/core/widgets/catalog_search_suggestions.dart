import 'package:material_ui/material_ui.dart';
import 'package:orbit_3d_flutter/core/utils/catalog_search_controller.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_focus.dart';

/// Titres proposés sous le champ de recherche d'un catalogue, dès
/// [kCatalogSearchMinLetters] lettres. Le choix d'un titre le recopie dans le
/// champ et filtre la grille dessus.
///
/// La liste s'insère en tête du volet de contenu (elle pousse la grille plutôt
/// que de la recouvrir) : à la télécommande, la flèche bas du champ mène donc
/// naturellement à la première proposition, puis à la grille.
class CatalogSearchSuggestions extends StatelessWidget {
  const CatalogSearchSuggestions({
    super.key,
    required this.search,
    this.onChosen,
  });

  final CatalogSearchController search;

  /// Appelé après le choix d'une proposition (rendre le focus au champ).
  final VoidCallback? onChosen;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: search,
      builder: (context, _) {
        if (!search.suggestionsVisible) return const SizedBox.shrink();
        return _PanelFocusScope(
          search: search,
          child: Material(
            color: Theme.of(context).colorScheme.surfaceContainerHigh,
            elevation: 3,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (index, title) in search.suggestions.indexed)
                  _SuggestionRow(
                    title: title,
                    focusNode: index == 0 ? search.firstSuggestionFocus : null,
                    onChosen: () {
                      search.applySuggestion(title);
                      onChosen?.call();
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Signale au contrôleur que le focus est dans la liste, et le lui retire quand
/// la liste disparaît (le nœud de focus détruit n'émet alors plus rien).
class _PanelFocusScope extends StatefulWidget {
  const _PanelFocusScope({required this.search, required this.child});

  final CatalogSearchController search;
  final Widget child;

  @override
  State<_PanelFocusScope> createState() => _PanelFocusScopeState();
}

class _PanelFocusScopeState extends State<_PanelFocusScope> {
  late final CatalogSearchController _search = widget.search;

  @override
  void dispose() {
    Future.microtask(() => _search.setPanelFocused(false));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onFocusChange: _search.setPanelFocused,
        child: widget.child,
      );
}

class _SuggestionRow extends StatelessWidget {
  const _SuggestionRow({
    required this.title,
    required this.onChosen,
    this.focusNode,
  });

  final String title;
  final VoidCallback onChosen;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return TvFocus(
      focusNode: focusNode,
      onActivate: onChosen,
      glow: false,
      focusScale: 1.0,
      child: InkWell(
        onTap: onChosen,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 7),
          child: Row(
            children: [
              Icon(Icons.search, size: 18, color: scheme.onSurfaceVariant),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
