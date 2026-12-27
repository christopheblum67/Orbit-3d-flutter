import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:orbit_3d_flutter/core/utils/xtream_taxonomy.dart';
import 'package:orbit_3d_flutter/core/widgets/edge_locked_focus_group.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';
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
    this.title,
    this.focusSelectedOnMount = false,
    this.increasedCounts = const {},
    this.onFocused,
    this.fontScale = 1,
    this.fontBoost = 0,
    this.spacingScale = 1,
  });

  final List<MediaCategory> categories;
  final String selectedId;
  final ValueChanged<String> onSelected;

  /// Appelé quand une catégorie reçoit le focus (sans la sélectionner) ;
  /// sert à précharger ses jaquettes.
  final ValueChanged<String>? onFocused;
  final String? title;
  final bool focusSelectedOnMount;
  final Map<String, ({int total, int added})> increasedCounts;

  /// Facteur appliqué à la taille des polices (0,5 = moitié moins grande).
  final double fontScale;

  /// Points ajoutés à la taille des polices, après [fontScale].
  final double fontBoost;

  /// Facteur appliqué aux marges et remplissages (0,5 = moitié moins).
  final double spacingScale;

  @override
  State<CategoriesRail> createState() => _CategoriesRailState();
}

/// Rail des catégories de Films et de Séries : espacements réduits de moitié
/// par rapport aux valeurs d'origine, polices réduites de moitié puis agrandies
/// de 4 pt. Live, Replay et Browse gardent les espacements et les polices
/// d'origine. Tous les rails reçoivent en plus [kRailFontExtra].
const double kCatalogRailFontScale = 0.5;
const double kCatalogRailFontBoost = 4;
const double kCatalogRailSpacingScale = 0.5;

/// Points ajoutés aux polices de tous les rails de catégories (écrans en
/// multi-grille : Live, Films, Séries, Replay, Browse), après l'échelle et
/// l'ajustement propres à chaque écran.
const double kRailFontExtra = 3;

class _CategoriesRailState extends State<CategoriesRail> {
  final ScrollController _scroll = ScrollController();
  final GlobalKey _railKey = GlobalKey();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Widget tileFor(MediaCategory category, bool isWide) {
    return _FocusableCategoryTile(
      key: ValueKey(category.id),
      name: XtreamTaxonomy.cleanCategory(category.name),
      count: category.count,
      addedCount: widget.increasedCounts[category.id]?.total == category.count
          ? widget.increasedCounts[category.id]!.added
          : 0,
      selected: category.id == widget.selectedId,
      initialFocus:
          widget.focusSelectedOnMount && category.id == widget.selectedId,
      compact: !isWide,
      fontScale: widget.fontScale,
      fontBoost: widget.fontBoost,
      spacingScale: widget.spacingScale,
      onTap: () => widget.onSelected(category.id),
      onFocused: widget.onFocused == null
          ? null
          : () => widget.onFocused!(category.id),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.sizeOf(context).width > 600;
    final scheme = Theme.of(context).colorScheme;
    final categories = widget.categories;
    final title = widget.title ?? AppLocalizations.of(context).categories;
    return Container(
      key: _railKey,
      width: isWide ? 208 : 140,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border: Border(
          right: BorderSide(
            color: const Color(0xFF8B5CF6).withValues(alpha: 0.55),
            width: 1.5,
          ),
        ),
      ),
      child: Stack(
        children: [
          const Positioned.fill(child: _ArcOverlay()),
          EdgeLockedFocusGroup(
            axis: Axis.vertical,
            child: SingleChildScrollView(
              controller: _scroll,
              // Toutes les tuiles restent construites : le focus D-pad doit pouvoir
              // atteindre les catégories hors écran.
              padding: EdgeInsets.symmetric(vertical: 12 * widget.spacingScale),
              child: Column(
                children: [
                  for (var i = 0; i < categories.length; i++)
                    if (i == 0 && isWide)
                      Padding(
                        padding:
                            EdgeInsets.only(left: 12 * widget.spacingScale),
                        child: Row(
                          children: [
                            Text(
                              title,
                              style: Theme.of(context)
                                  .textTheme
                                  .labelMedium
                                  ?.copyWith(
                                    fontSize: 13 * widget.fontScale +
                                        widget.fontBoost +
                                        kRailFontExtra,
                                    color: scheme.primary,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.4,
                                  ),
                            ),
                            Expanded(child: tileFor(categories[i], isWide)),
                          ],
                        ),
                      )
                    else
                      tileFor(categories[i], isWide),
                ],
              ),
            ),
          ),
        ],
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
    this.fontScale = 1,
    this.fontBoost = 0,
    this.spacingScale = 1,
  });

  final VoidCallback? onFocused;

  final String name;
  final bool selected;
  final bool compact;
  final VoidCallback onTap;
  final bool initialFocus;
  final int count;
  final int addedCount;
  final double fontScale;
  final double fontBoost;
  final double spacingScale;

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
            horizontal: (widget.compact ? 4 : 6) * widget.spacingScale,
            vertical: 0.5 * widget.spacingScale,
          ),
          padding: EdgeInsets.symmetric(
            horizontal: (widget.compact ? 8 : 16) * widget.spacingScale,
            vertical: (widget.compact ? 6 : 5) * widget.spacingScale,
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
            crossAxisAlignment: CrossAxisAlignment.stretch,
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
                textAlign: TextAlign.start,
                style: TextStyle(
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color:
                      selected || showRing ? scheme.primary : scheme.onSurface,
                  fontSize: (widget.compact ? 11 : 12.5) * widget.fontScale +
                      widget.fontBoost +
                      kRailFontExtra,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Calque décoratif superposé à la colonne : un quart de cercle dont l'arc
/// épouse le bord droit du rail. Les couleurs viennent du `ColorScheme` et
/// l'intensité s'adapte aux thèmes clair et sombre ; il ne capte aucun focus.
class _ArcOverlay extends StatelessWidget {
  const _ArcOverlay();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _ArcPainter(
            primary: scheme.primary,
            accent: scheme.tertiary,
            dark: scheme.brightness == Brightness.dark,
          ),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _ArcPainter extends CustomPainter {
  _ArcPainter({
    required this.primary,
    required this.accent,
    required this.dark,
  });

  final Color primary;
  final Color accent;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    // Sommet de l'arc côté ancrage (bord gauche), courbe ouverte vers la droite.
    final radius = math.min(size.width * 0.92, size.height * 0.5);
    final center = Offset(0, size.height * 0.5);
    final rect = Rect.fromCircle(center: center, radius: radius);
    final glow = dark ? 0.16 : 0.10;
    final line = dark ? 0.70 : 0.55;

    canvas.save();
    canvas.clipRect(Offset.zero & size);

    // Halo doux qui s'estompe vers l'intérieur du rail.
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            Colors.transparent,
            primary.withValues(alpha: glow),
          ],
          stops: const [0.78, 1],
        ).createShader(rect),
    );

    // Large bande translucide le long de l'arc.
    canvas.drawCircle(
      center,
      radius - 5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 10
        ..color = primary.withValues(alpha: glow * 0.8)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );

    // Liseré net en dégradé principal → accent, plus marqué au centre.
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            primary.withValues(alpha: 0),
            primary.withValues(alpha: line),
            accent.withValues(alpha: line),
            accent.withValues(alpha: 0),
          ],
          stops: const [0, 0.3, 0.7, 1],
        ).createShader(Offset.zero & size),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ArcPainter old) =>
      old.primary != primary || old.accent != accent || old.dark != dark;
}
