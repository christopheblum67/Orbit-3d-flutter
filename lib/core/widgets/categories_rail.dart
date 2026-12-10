import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:orbit_3d_flutter/core/utils/xtream_taxonomy.dart';
import 'package:orbit_3d_flutter/core/widgets/edge_locked_focus_group.dart';
import 'package:orbit_3d_flutter/models/category.dart';

/// Barre latérale de catégories, fixe à gauche.
///
/// - Sur petit écran : format compact (~76px, icônes + libellés courts)
///   pour préserver l'espace du contenu.
/// - Sur grand écran : format large (180px, libellés complets).
///
/// Compatible TV : chaque tuile est focusable au D-pad (haut/bas) avec un
/// indicateur de focus visible, et activable via OK/Entrée ou au tap.
class CategoriesRail extends StatefulWidget {
  const CategoriesRail({
    super.key,
    required this.categories,
    required this.selectedId,
    required this.onSelected,
    this.title = 'Catégories',
    this.focusSelectedOnMount = false,
    this.increasedCounts = const {},
    this.onFocused,
  });

  final List<MediaCategory> categories;
  final String selectedId;
  final ValueChanged<String> onSelected;

  /// Appelé quand une catégorie reçoit le focus (sans la sélectionner) ;
  /// sert à précharger ses jaquettes.
  final ValueChanged<String>? onFocused;
  final String title;
  final bool focusSelectedOnMount;
  final Map<String, ({int total, int added})> increasedCounts;

  @override
  State<CategoriesRail> createState() => _CategoriesRailState();
}

class _CategoriesRailState extends State<CategoriesRail> {
  final ScrollController _scroll = ScrollController();
  final GlobalKey _railKey = GlobalKey();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Widget tileFor(MediaCategory category, bool isWide, double arcShift) {
    return _ArcTile(
      railKey: _railKey,
      scroll: _scroll,
      maxShift: arcShift,
      child: _FocusableCategoryTile(
        key: ValueKey(category.id),
        name: XtreamTaxonomy.cleanCategory(category.name),
        count: category.count,
        addedCount:
            widget.increasedCounts[category.id]?.total == category.count
                ? widget.increasedCounts[category.id]!.added
                : 0,
        selected: category.id == widget.selectedId,
        initialFocus:
            widget.focusSelectedOnMount && category.id == widget.selectedId,
        compact: !isWide,
        onTap: () => widget.onSelected(category.id),
        onFocused: widget.onFocused == null
            ? null
            : () => widget.onFocused!(category.id),
      ),
    );
  }
  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.sizeOf(context).width > 600;
    final scheme = Theme.of(context).colorScheme;
    final arcShift = isWide ? 22.0 : 10.0;
    final categories = widget.categories;
    final title = widget.title;
    return Container(
      key: _railKey,
      width: isWide ? 208 : 140,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border: Border(
          right: BorderSide(
            color: scheme.outlineVariant.withValues(alpha: 0.5),
          ),
        ),
      ),
      child: EdgeLockedFocusGroup(
        axis: Axis.vertical,
        child: SingleChildScrollView(
          controller: _scroll,
          // Toutes les tuiles restent construites : le focus D-pad doit pouvoir
          // atteindre les catégories hors écran.
          padding: EdgeInsets.fromLTRB(0, 12, arcShift, 12),
          child: Column(children: [
            for (var i = 0; i < categories.length; i++)
              if (i == 0 && isWide)
                Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: Row(children: [
                    Text(
                      title,
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                            color: scheme.primary,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.4,
                          ),
                    ),
                    Expanded(child: tileFor(categories[i], isWide, arcShift)),
                  ]),
                )
              else
                tileFor(categories[i], isWide, arcShift),          ],),
        ),
      ),
    );
  }
}

class _FocusableCategoryTile extends StatefulWidget {
  const _FocusableCategoryTile({
    super.key,
    required this.name,
    required this.selected,
    required this.compact,
    required this.onTap,
    required this.initialFocus,
    this.count = 0,
    this.addedCount = 0,
    this.onFocused,
  });

  final VoidCallback? onFocused;

  final String name;
  final bool selected;
  final bool compact;
  final VoidCallback onTap;
  final bool initialFocus;
  final int count;
  final int addedCount;

  @override
  State<_FocusableCategoryTile> createState() => _FocusableCategoryTileState();
}

class _FocusableCategoryTileState extends State<_FocusableCategoryTile> {
  final FocusNode _focusNode = FocusNode();
  bool _hasFocus = false;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChanged);
    if (widget.initialFocus) {
      final previousFocus = FocusManager.instance.primaryFocus;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            FocusManager.instance.primaryFocus == previousFocus &&
            _focusNode.canRequestFocus) {
          _focusNode.requestFocus();
        }
      });
    }
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChanged);
    _focusNode.dispose();
    super.dispose();
  }

  void _onFocusChanged() {
    final focused = _focusNode.hasFocus;
    if (focused != _hasFocus) {
      setState(() => _hasFocus = focused);
      if (focused) widget.onFocused?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final selected = widget.selected;
    final showRing = _hasFocus;
    return Focus(
      focusNode: _focusNode,
      canRequestFocus: true,
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            (event.logicalKey == LogicalKeyboardKey.enter ||
                event.logicalKey == LogicalKeyboardKey.select ||
                event.logicalKey == LogicalKeyboardKey.gameButtonA ||
                event.logicalKey == LogicalKeyboardKey.space)) {
          widget.onTap();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: InkWell(
        onTap: widget.onTap,
        canRequestFocus: false,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          margin: EdgeInsets.symmetric(
            horizontal: widget.compact ? 4 : 6,
            vertical: 2,
          ),
          padding: EdgeInsets.symmetric(
            horizontal: widget.compact ? 8 : 16,
            vertical: widget.compact ? 14 : 10,
          ),
          decoration: BoxDecoration(
            color: showRing
                ? Color.alphaBlend(
                    scheme.primaryContainer.withValues(alpha: 0.5),
                    scheme.surfaceContainerLow,
                  )
                : selected
                    ? scheme.primaryContainer.withValues(alpha: 0.5)
                    : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: showRing ? scheme.primary : Colors.transparent,
              width: _hasFocus ? 2.5 : 1.5,
            ),
            boxShadow: _hasFocus
                ? [
                    BoxShadow(
                      color: scheme.primary.withValues(alpha: 0.35),
                      blurRadius: 12,
                      offset: const Offset(0, 0),
                    ),
                  ]
                : null,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: widget.name),
                    if (widget.count > 0)
                      TextSpan(
                        text: ' (${widget.count})',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    if (widget.addedCount > 0)
                      TextSpan(
                        text: ' (+${widget.addedCount})',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: scheme.error,
                        ),
                      ),
                  ],
                ),
                maxLines: 3,
                overflow: TextOverflow.visible,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color:
                      selected || showRing ? scheme.primary : scheme.onSurface,
                  fontSize: widget.compact ? 12 : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Décale horizontalement chaque tuile selon sa hauteur dans le rail : le
/// milieu avance, les extrémités reculent, ce qui dessine un arc de cercle
/// sur le côté gauche (effet « roue »).
class _ArcTile extends StatefulWidget {
  const _ArcTile({
    required this.railKey,
    required this.scroll,
    required this.maxShift,
    required this.child,
  });

  final GlobalKey railKey;
  final ScrollController scroll;
  final double maxShift;
  final Widget child;

  @override
  State<_ArcTile> createState() => _ArcTileState();
}

class _ArcTileState extends State<_ArcTile> {
  double _dx = 0;

  @override
  void initState() {
    super.initState();
    widget.scroll.addListener(_update);
    WidgetsBinding.instance.addPostFrameCallback((_) => _update());
  }

  @override
  void didUpdateWidget(covariant _ArcTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    WidgetsBinding.instance.addPostFrameCallback((_) => _update());
  }

  @override
  void dispose() {
    widget.scroll.removeListener(_update);
    super.dispose();
  }

  void _update() {
    if (!mounted) return;
    final tile = context.findRenderObject();
    final rail = widget.railKey.currentContext?.findRenderObject();
    if (tile is! RenderBox ||
        rail is! RenderBox ||
        !tile.attached ||
        !rail.attached ||
        !tile.hasSize ||
        !rail.hasSize ||
        rail.size.height <= 0) {
      return;
    }
    final center =
        tile.localToGlobal(tile.size.center(Offset.zero), ancestor: rail);
    final half = rail.size.height / 2;
    final y = ((center.dy - half) / half).clamp(-1.0, 1.0);
    // Le milieu du rail reste en place, les bords reculent vers la droite.
    final shift = widget.maxShift * (1 - math.sqrt(1 - y * y));
    if ((shift - _dx).abs() > 0.5) setState(() => _dx = shift);
  }

  @override
  Widget build(BuildContext context) =>
      Transform.translate(offset: Offset(_dx, 0), child: widget.child);
}