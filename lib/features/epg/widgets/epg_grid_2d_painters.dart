part of 'epg_grid_2d_view.dart';

/// Largeur de la colonne des noms de chaînes, en px logiques.
///
/// Source unique. C'est aussi l'abscisse de départ de l'axe du temps.
@visibleForTesting
const double kChannelWidth = 140.0;

/// Marge intérieure du titre d'un programme, à gauche comme à droite.
@visibleForTesting
const double kTitlePaddingH = 6.0;

/// Largeur minimale pour écrire un titre, une fois la marge retirée.
///
/// En dessous, `TextPainter` ne produit qu'une colonne de lettres broyées :
/// plus illisible que rien du tout. Le seuil historique (`width > 26`)
/// laissait passer des blocs de 26 à 38 px pour lesquels `maxWidth` tombait
/// sous 14 px. Mesuré au zoom le plus dézoomé (1,0 px/min), un programme de
/// 30 min fait 28 px de bloc, donc 16 px de texte : juste au-dessus, et
/// lisible pour un mot.
@visibleForTesting
const double kTitleMinReadableWidth = 12.0;

/// Marge de culling horizontale, en pixels, pour une densité donnée.
@visibleForTesting
double cullMarginFor(double pixelsPerMinute) => pixelsPerMinute * 60.0;

/// Plancher de largeur d'un bloc, en px.
///
/// Ne sert qu'à garder VISIBLE et cliquable un bloc dont la durée réelle
/// donnerait moins de 4 px (programme très court, ou zoom très dézoomé). Il est
/// volontairement minuscule : l'ancien plancher de 40 px faisait déborder
/// chaque bloc sur ses voisins, et le culling occultait alors la suite de la
/// grille. Sur un appareil Android ancien, où le zoom minimum est atteint
/// souvent, ce plancher borne le recouvrement à 4 px au lieu de plusieurs
/// centaines.
@visibleForTesting
const double kMinProgramBlockWidth = 4.0;

/// Couleur de l'indicateur « en direct ».
///
/// Alignée sur la ligne « maintenant » (`#FF5252`) : les deux désignent le même
/// instant, ils doivent se lire comme un seul repère.
const Color kLiveIndicatorColor = Color(0xFFFF5252);

/// Rayon de la pastille « en direct », en px logiques.
const double kLiveDotRadius = 3.0;

/// Espace entre la pastille, le libellé et le titre, en px logiques.
const double kLiveDotGap = 4.0;

/// Largeur de bloc à partir de laquelle le libellé « en direct » est écrit.
///
/// En dessous, seule la pastille reste : écrire le libellé dans un bloc trop
/// étroit écraserait le titre — c'était exactement le défaut d'origine, où
/// « DIRECT » et le titre partageaient la même abscisse et le titre gagnait
/// toujours.
const double kLiveLabelMinWidth = 72.0;

/// Abscisse du bord gauche d'un bloc, en px, dans le repère [gridStartTime].
///
/// Fonction pure, extraite du `paint` pour être verrouillée par un test : c'est
/// elle qui garantit que deux programmes de la même tranche horaire ne se
/// superposent plus. [start] peut précéder [gridStartTime] (programme à cheval
/// sur minuit) : le résultat est alors négatif, et c'est le culling qui s'en
/// charge.
@visibleForTesting
double programLeftPx(
  DateTime start,
  DateTime gridStartTime,
  double pixelsPerMinute,
) =>
    start.difference(gridStartTime).inSeconds / 60.0 * pixelsPerMinute;

/// Largeur d'un bloc, en px : durée réelle × échelle, plancher
/// [kMinProgramBlockWidth].
///
/// Pas de gouttière soustraite : les tuiles sont volontairement pleine largeur
/// (chaque bloc va jusqu'au début du suivant), ce qui évite les fentes
/// claires qui se lisaient comme des trous d'EPG.
@visibleForTesting
double programWidthPx(int durationMinutes, double pixelsPerMinute) {
  final raw = durationMinutes * pixelsPerMinute;
  return raw < kMinProgramBlockWidth ? kMinProgramBlockWidth : raw;
}

/// Abscisse ÉCRAN (0 = bord gauche du canvas de la ligne) d'une position
/// ABSOLUE de la journée.
///
/// Le canvas de chaque ligne ne montre qu'une tranche de la journée : toute
/// abscisse issue de [programLeftPx] (donc relative à minuit, jusqu'à 5760 px)
/// doit passer par ici avant d'être dessinée.
///
/// Oublier cet appel — le défaut qui touchait le titre et le badge « REPLAY » —
/// peignait le texte à sa position absolue, hors du canvas dès que la grille
/// est défilée : les blocs restaient visibles mais vides de texte, ce qui se
/// lisait comme « aucun programme dans la grille ».
///
/// Source unique : fond, titre et badge appellent cette fonction, donc ils ne
/// peuvent plus diverger.
@visibleForTesting
double screenXFor(double absolutePx, double horizontalOffset) =>
    absolutePx - horizontalOffset;

/// Abscisse de départ de l'axe des heures.
@visibleForTesting
double axisLeftInset() => kChannelWidth;

/// Bouton du bandeau d'axe.
///
/// Les trois boutons occupent la bande des noms de chaînes, 144 px. Un
/// `IconButton` fait 40 px en densité compacte, et ne respecte pas
/// `tightFor` : il faut donc compter 3 × 40 = 120 px et ne rien ajouter à
/// côté. C'est pour cela que le facteur de zoom vit dans les info-bulles
/// plutôt qu'en texte à côté des boutons.
///
/// C'est un vrai `IconButton`, et non un `InkWell` nu : l'info-bulle,
/// l'ondulation et surtout le **focus** en dépendent. Un `InkWell` ne reçoit
/// pas le focus, et les boutons devenaient inatteignables au D-pad — le zoom
/// était alors inutilisable à la télécommande.
class _AxisButton extends StatelessWidget {
  const _AxisButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.color = Colors.white70,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: Icon(icon, size: 18),
      tooltip: tooltip,
      color: color,
      padding: EdgeInsets.zero,
      visualDensity: VisualDensity.compact,
      onPressed: onPressed,
    );
  }
}

/// Programme préparé pour le rendu (positions précalculées une fois).
///
/// [left] et [width] sont calculés à la construction du cache, à partir de
/// l'heure réelle (`startTime`/`durationMinutes`) et de l'origine de la
/// journée. La grille a un temps quantifié les programmes en créneaux de 2 h :
/// tous ceux d'un même créneau recevaient la MÊME abscisse et se masquaient
/// les uns les autres. On revient à un placement exact.
class _RenderProgram {
  final EPGProgram program;

  /// Abscisse du bord gauche, en px, depuis l'origine de la journée.
  /// Négative pour un programme commencé la veille.
  final double left;

  /// Largeur réelle en px : `durée × échelle`, plancher [kMinProgramBlockWidth].
  final double width;

  final bool isLive;
  final bool replayable;

  const _RenderProgram({
    required this.program,
    required this.left,
    required this.width,
    required this.isLive,
    this.replayable = false,
  });
}

/// Ligne « maintenant », peinte en surcouche sur toute la hauteur de la grille.
///
/// ## Pourquoi une surcouche
///
/// La grille est virtualisée : une chaîne = un `CustomPaint`. La ligne était
/// tracée dans chaque canvas, donc 628 fois, et s'arrêtait au bord de chaque
/// ligne — elle se lisait comme une colonne de tirets, pas comme un repère
/// temporel. Une seule instance, au-dessus de tout, donne une vraie ligne
/// verticale continue, et traverse aussi la colonne des noms : c'est le repère
/// qui relie l'heure de la frise aux programmes de toutes les chaînes.
///
/// ## Les deux rouges
///
/// Un rouge clair (`#FF5252`) pour la ligne elle-même et un rouge sombre
/// (`#8E0000`) pour son halo : le halo donne l'épaisseur sans épaissir le trait,
/// et le contraste reste lisible sur un programme en cours (fond violet) comme
/// sur un bloc de trou (fond quasi transparent).
/// Abscisse écran de la ligne « maintenant », en px logiques.
///
/// Fonction pure, extraite du `build` pour être testable : là, aucune
/// assertion ne pouvait l'atteindre.
///
/// La formule est `channelWidth + timePixels - offset`, SANS gouttière.
/// L'overlay est dans un `Positioned.fill` qui commence au bord gauche de
/// l'écran, donc il doit sauter les 140 px de la colonne des noms — et rien
/// d'autre. Les programmes sont dessinés dans un canvas qui démarre lui aussi
/// après les 140 px exacts. Ajouter 4 px ici décalait la ligne vers la droite
/// de 4 px par rapport aux programmes qu'elle marque : 1 min à 4 px/min, et
/// 4 min à 1 px/min.
@visibleForTesting
double nowLineX({
  required double channelWidth,
  required double timePixels,
  required double offset,
}) =>
    channelWidth + timePixels - offset;

class _NowLineOverlay extends StatelessWidget {
  const _NowLineOverlay({
    required this.controller,
    required this.channelWidth,
  });

  /// Source unique de vérité pour l'heure, l'échelle et le décalage.
  ///
  /// L'overlay lisait ses propres champs (`gridStartTime`, `pixelsPerMinute`,
  /// `horizontalOffset`) alors que la frise lit le contrôleur. Les deux
  /// divergeaient : le zoom change `pixelsPerMinute` dans le contrôleur, et le
  /// défilement écrit dans `gridOffset` — donc la ligne rouge n'était plus
  /// alignée sur la pastille de l'heure réelle. En repassant par le contrôleur,
  /// les deux affichages ne peuvent plus diverger.
  final EpgTimelineController controller;

  /// Largeur de la colonne des noms, traversée par la ligne.
  final double channelWidth;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<double>(
      valueListenable: controller.gridOffset,
      builder: (context, offset, _) {
        return ValueListenableBuilder<DateTime>(
          valueListenable: controller.now,
          builder: (context, now, _) {
            final x = nowLineX(
              channelWidth: channelWidth,
              timePixels: controller.timeToPixels(now),
              offset: offset,
            );

            // Mesure du décalage, et non plus supposition.
            //
            // « La ligne rouge n'est pas à la bonne heure » a resistsé à une
            // correction : la ligne et la frise partageaient déjà le même
            // contrôleur. Reste à savoir de combien elles divergent, et dans
            // quel sens — sans nombre, tout correctif suivant serait une
            // hypothèse de plus.
            //
            // On relit l'heure que la frise affichera à cette position x, via
            // la conversion aller-retour, en retirant la colonne des noms que
            // la ligne franchit. La gouttière n'est ni ajoutée ni retranchée :
            // elle n'existe pas dans le layout, et la prendre ici rendait la
            // mesure incohérente avec le tracé.
            final axisTime = controller.pixelsToTime(
              x - channelWidth + offset,
            );
            final drift = now.difference(axisTime).inSeconds;
            if (drift.abs() >= 30) {
              // Ce build tourne à chaque défilement horizontal : avec un
              // décalage persistant, le bilan partait en logcat à chaque
              // frame. `debug` le limite au build de dev.
              LoggerService.instance.debug(
                'EPG : ligne « maintenant » décalée de ${drift}s — '
                'axe=$axisTime grille=$now '
                '(décalage=$offset, colonne=$channelWidth, '
                'densité=${controller.pixelsPerMinuteValue})',
                tag: 'epg',
              );
            }

            return ExcludeSemantics(
              child: CustomPaint(
                painter: _NowLinePainter(x),
                // La ligne est un repère, jamais une cible : sans `IgnorePointer`
                // elle absorberait les appuis destinés aux programmes.
                size: Size.infinite,
              ),
            );
          },
        );
      },
    );
  }
}

class _NowLinePainter extends CustomPainter {
  _NowLinePainter(this.x);

  final double x;

  /// Rouge du trait, lisible sur fond sombre comme sur fond violet.
  ///
  /// Légèrement translucide : la ligne reste le repère « maintenant » mais ne
  /// biffe plus les titres qu'elle traverse.
  static final Color _core = const Color(0xFFFF5252).withValues(alpha: 0.8);

  /// Rouge du halo : même teinte, faible luminance.
  static final Color _halo = const Color(0xFF8E0000).withValues(alpha: 0.35);

  @override
  void paint(Canvas canvas, Size size) {
    if (x < -8 || x > size.width + 8) return;

    // Halo sombre : donne l'épaisseur perçue sans épaissir le trait.
    canvas.drawLine(
      Offset(x, 0),
      Offset(x, size.height),
      Paint()
        ..color = _halo
        ..strokeWidth = 4,
    );
    // Trait clair au centre.
    canvas.drawLine(
      Offset(x, 0),
      Offset(x, size.height),
      Paint()
        ..color = _core
        ..strokeWidth = 2,
    );
    // Pointe en haut : indique le haut de la grille (l'heure la plus ancienne).
    final tip = Path()
      ..moveTo(x, 0)
      ..lineTo(x - 5, -0)
      ..lineTo(x + 5, 0)
      ..close();
    canvas.drawPath(tip, Paint()..color = _core);
  }

  @override
  bool shouldRepaint(covariant _NowLinePainter old) => old.x != x;
}

/// Peintre haute performance pour la grille EPG (canvas unique).
/// Repeint uniquement sur les notifiers reçus (hover, "now", scroll), pas à
/// chaque build du widget.
class _EpgGridPainter extends CustomPainter {
  final ColorScheme scheme;
  final List<String> channels;
  final DateTime gridStartTime;
  final double pixelsPerMinute;
  final double rowHeight;
  final double channelWidth;
  final double viewportWidth;
  final String emptyLabel;

  /// Vrai pendant le chargement initial : une ligne encore vide s'affiche en
  /// blocs fantômes au lieu du libellé « aucune donnée ».
  final bool skeleton;
  final TextDirection textDirection;
  final ValueListenable<double>? horizontalOffset;
  final double Function() verticalOffsetOf;
  final ValueListenable<Offset?>? touchPosition;

  /// Cellule désignée au D-pad (télécommande TV), à mettre en évidence.
  ///
  /// Écoutée via `repaint` (comme le survol) : la navigation TV repeint donc
  /// une ligne sans reconstruire le widget.
  final ValueListenable<_GridFocusCell?>? focusCell;

  /// Notifié quand le cache de rendu est reconstruit.
  ///
  /// Écouté via `repaint` : c'est lui qui fait repeindre une ligne déjà
  /// construite, donc déjà displayée avec une map périmée.
  final ValueListenable<int>? dataRevision;

  /// Index de la chaîne peinte par CE canvas.
  ///
  /// Une ligne = un canvas. Le peintre ne boucle donc plus sur toutes les
  /// chaînes : c'est la virtualisation qui rend la grille affichable, et c'est
  /// elle qui supprime l'empreinte mémoire délirante.
  final int channelIndex;

  /// Libellé « en direct », résolu par l'écran (`epgLiveNow`).
  ///
  /// Le painter n'a pas de `BuildContext` : le texte est lu dans le `build` puis
  /// passé ici, pour que l'indicateur suive la langue de l'application.
  final String liveLabel;

  /// Lecture différée du cache de rendu.
  ///
  /// Le painter ne reçoit pas la map : il la lit au moment du paint. Capturer
  /// la map à la construction figeait le premier état (vide) dans chaque ligne
  /// déjà displayée, et aucun rebuild ne venait la corriger.
  final Map<String, List<_RenderProgram>> Function() renderCacheOf;

  _EpgGridPainter({
    required this.scheme,
    required this.channels,
    required this.renderCacheOf,
    required this.gridStartTime,
    required this.pixelsPerMinute,
    required this.rowHeight,
    required this.channelWidth,
    required this.viewportWidth,
    required this.channelIndex,
    required this.emptyLabel,
    required this.textDirection,
    required this.liveLabel,
    required this.horizontalOffset,
    required this.verticalOffsetOf,
    required this.touchPosition,
    required this.focusCell,
    required this.dataRevision,
    this.skeleton = false,
    super.repaint,
  });

  /// Range de rendu : petit dépassement autour du viewport pour garder les
  /// bordures des barres à cheval sur le bord visible.
  (double, double) get _cullRange {
    final offset = horizontalOffset?.value ?? 0.0;
    // Marge exprimée en TEMPS, pas en pixels.
    //
    // Fixée à 240 px, elle valait 1 h au zoom par défaut (4 px/min) mais 4 h au
    // zoom le plus dézoomé (1 px/min) : le comportement visible changeait avec
    // le zoom. Une heure de marge donne la même garantie partout — 240 px à
    // 4 px/min, 60 px à 1 px/min.
    final margin = cullMarginFor(pixelsPerMinute);
    return (offset - margin, offset + viewportWidth + margin);
  }

  /// Programme sous le pointeur (highlight seul, sans rebuild du widget).
  ///
  /// Le pointeur est exprimé dans le repère de CE canvas (une ligne), donc on
  /// ne cherche que parmi les programmes de cette chaîne.
  _RenderProgram? _resolveHovered(Offset? pos) {
    if (pos == null) return null;
    final rowY = pos.dy +
        verticalOffsetOf() -
        channelIndex * EpgGrid2DViewState.kRowStride;
    if (rowY < 0 || rowY > rowHeight) return null;
    final ch = channels[channelIndex];
    // `pos.dx` est relatif au canvas de la ligne (tranche visible), alors que
    // `rp.left` est ABSOLU depuis minuit : sans cette conversion, la
    // surbrillance suivait le programme situé à la même abscisse près de
    // minuit au lieu de celui sous le pointeur.
    final absolute = pos.dx + (horizontalOffset?.value ?? 0.0);
    for (final rp in renderCacheOf()[ch] ?? const <_RenderProgram>[]) {
      if (absolute >= rp.left && absolute < rp.left + rp.width) {
        return rp;
      }
    }
    return null;
  }

  /// Vrai si [rp] est la cellule désignée au D-pad sur CETTE ligne.
  ///
  /// Comparaison par identité de programme (début) et non par référence :
  /// l'objet `_RenderProgram` est recréé à chaque reconstruction du cache.
  bool _isFocusedCell(_RenderProgram rp) {
    final cell = focusCell?.value;
    return cell != null &&
        cell.channelIndex == channelIndex &&
        cell.start == rp.program.start;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final isDark = scheme.brightness == Brightness.dark;
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = isDark ? const Color(0xFF0D0E12) : scheme.surface,
    );

    // Lignes de séparation horizontales (entre chaînes)
    // Séparateur entre deux lignes : sur un canvas par ligne, c'est le bord
    // haut qui sépare celle-ci de la précédente.
    final linePaint = Paint()
      ..color = isDark ? Colors.white12 : scheme.outlineVariant
      ..strokeWidth = 1;
    canvas.drawLine(const Offset(0, 0), Offset(size.width, 0), linePaint);

    final (cullMin, cullMax) = _cullRange;
    // Positions absolues dans la journée (0 → 5760 px) : le canvas ne montre
    // que la tranche visible, donc on les ramène à l'écran via `screenXFor`.
    final screenOffset = horizontalOffset?.value ?? 0.0;
    final hovered = _resolveHovered(touchPosition?.value);

    final ch = channels[channelIndex];
    final programs = renderCacheOf()[ch] ?? const <_RenderProgram>[];
    {
      final y = 2.0;
      final h = rowHeight - 4;

      for (final rp in programs) {
        // Culling : on ne dessine/layout que les barres visibles dans le
        // viewport + marge (évite ~des milliers de TextPainter hors écran).
        final left = rp.left;
        final width = rp.width;
        if (left + width < cullMin || left > cullMax) continue;

        // Abscisse ÉCRAN du bord gauche du bloc : partagée par le fond, le
        // titre et le badge REPLAY (source unique `screenXFor`).
        final screenLeft = screenXFor(left, screenOffset);

        final isHovered = rp == hovered;
        final isFocused = _isFocusedCell(rp);
        final rect = RRect.fromRectAndRadius(
          Rect.fromLTWH(screenLeft, y, width, h),
          const Radius.circular(6),
        );

        // Un bloc de trou n'est pas un programme : il doit se lire comme une
        // absence de données, pas comme une émission sans titre. Fond vide,
        // bordure discrète, texte attenué.
        final isDummy = rp.program.isDummy;
        final bgPaint = Paint()
          ..color = isDummy
              ? const Color(0x00000000)
              : isDark
                  ? (rp.isLive
                      ? const Color(0xFF2D224D)
                      : (isHovered || isFocused
                          ? const Color(0xFF2A2F3A)
                          : const Color(0xFF1C1F26)))
                  : (rp.isLive
                      ? scheme.primaryContainer
                      : (isHovered || isFocused
                          ? scheme.surfaceContainerHighest
                          : scheme.surfaceContainer));
        if (isDummy) {
          canvas.drawRRect(
            rect,
            Paint()
              ..color = (isDark ? Colors.white : scheme.onSurface)
                  .withValues(alpha: 0.02)
              ..style = PaintingStyle.fill,
          );
        } else {
          canvas.drawRRect(rect, bgPaint);
        }

        final borderPaint = Paint()
          ..style = PaintingStyle.stroke
          // Le focus D-pad est plus épais : à plusieurs mètres d'un téléviseur,
          // une bordure de 1 px violette se confond avec la surbrillance de
          // survol. C'est le seul repère de « où je suis » à la télécommande.
          ..strokeWidth = isFocused ? 2.5 : 1.0
          ..color = isFocused
              ? Colors.amber
              : isDummy
                  ? (isDark ? Colors.white10 : scheme.outlineVariant)
                      .withValues(alpha: 0.4)
                  : rp.isLive
                      ? const Color(0xFF8B5CF6)
                      : (isHovered
                          ? const Color(0xFF8B5CF6).withValues(alpha: 0.5)
                          : (isDark ? Colors.white10 : scheme.outlineVariant));
        if (isDummy && !isFocused) {
          // Bordure en pointillés : le motif dit « il n'y a rien ici » sans
          // competing avec les programmes voisins. Un bloc de trou FOCALISÉ
          // reçoit en revanche l'anneau plein : sans lui, la télécommande
          // semblait « perdue » en traversant une zone sans données.
          _drawDashedRect(canvas, rect, borderPaint);
        } else {
          canvas.drawRRect(rect, borderPaint);
        }

        // Contenu du bloc : pastille « en direct », puis éventuellement son
        // libellé, puis le titre — tous posés SÉQUENTIELLEMENT depuis la
        // gauche. C'est la correction du défaut d'origine : « DIRECT » et le
        // titre partageaient la même abscisse (`rp.left + 6`) et se
        // recouvraient, le titre passant toujours au-dessus.
        var contentLeft = screenLeft + kTitlePaddingH;
        if (rp.isLive && !isDummy) {
          final centerY = y + h / 2;
          canvas.drawCircle(
            Offset(contentLeft + kLiveDotRadius, centerY),
            kLiveDotRadius,
            Paint()..color = kLiveIndicatorColor,
          );
          contentLeft += kLiveDotRadius * 2 + kLiveDotGap;
          // Le libellé n'est écrit que si le bloc peut le porter sans écraser
          // le titre : en dessous de [kLiveLabelMinWidth], la pastille suffit à
          // dire « en direct ».
          if (rp.width >= kLiveLabelMinWidth) {
            final livePainter = TextPainter(
              text: TextSpan(
                text: liveLabel,
                style: const TextStyle(
                  color: kLiveIndicatorColor,
                  fontSize: 9,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.4,
                ),
              ),
              textDirection: textDirection,
              maxLines: 1,
            )..layout();
            livePainter.paint(
              canvas,
              Offset(contentLeft, centerY - livePainter.height / 2),
            );
            contentLeft += livePainter.width + kLiveDotGap;
          }
        }
        if (contentLeft < kTitlePaddingH) contentLeft = kTitlePaddingH;

        // Titre du programme, adapté à la place restante.
        //
        // Le seuil est dérivé de la marge intérieure : il faut de la place pour
        // au moins quelques caractères, sinon n'écrire rien. L'ancien
        // `width > 26` produisait deux défauts opposés — du texte broyé entre
        // 26 et 38 px, et un bloc totalement vide en dessous, ce qui se lisait
        // comme une description disparue au défilement.
        final textMaxWidth =
            screenLeft + rp.width - kTitlePaddingH - contentLeft;
        if (textMaxWidth >= kTitleMinReadableWidth) {
          final textPainter = TextPainter(
            text: TextSpan(
              text: rp.program.title,
              style: TextStyle(
                color: isDark
                    ? (isDummy ? Colors.white38 : Colors.white70)
                    : (isDummy ? scheme.onSurfaceVariant : scheme.onSurface),
                fontWeight: isDummy ? FontWeight.w400 : FontWeight.bold,
                fontSize: 12,
              ),
            ),
            textDirection: textDirection,
            maxLines: 1,
            ellipsis: '…',
          );
          textPainter.layout(maxWidth: textMaxWidth);
          textPainter.paint(
            canvas,
            Offset(contentLeft, y + (h - textPainter.height) / 2),
          );
        }

        // Badge "replay" pour les programmes terminés des chaînes DVR
        if (rp.replayable && rp.width > 34) {
          final replayPainter = TextPainter(
            text: TextSpan(
              text: '↺ REPLAY',
              style: TextStyle(
                color:
                    isDark ? const Color(0xFF6EE7B7) : const Color(0xFF006C4C),
                fontSize: 9,
                fontWeight: FontWeight.bold,
                letterSpacing: 0.4,
              ),
            ),
            textDirection: TextDirection.ltr,
          );
          replayPainter.layout();
          replayPainter.paint(
            canvas,
            Offset(
              screenLeft + rp.width - replayPainter.width - 6,
              y + h - 14,
            ),
          );
        }
      }

      // Chaîne sans aucun programme sur la fenêtre affichée : on l'annonce
      // explicitement.
      //
      // Laissait la ligne entièrement vide, ce qui est ambigu : impossible de
      // distinguer « cette chaîne n'a pas d'EPG » d'un bug d'affichage ou
      // d'un décalage de grille. Un libellé rend l'information lisible et
      // évite au lecteur de croire que l'application est cassée.
      final cell = focusCell?.value;
      if (cell?.channelIndex == channelIndex && cell?.start == null) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(
              1,
              y,
              (size.width - 2).clamp(0.0, double.infinity),
              h,
            ),
            const Radius.circular(6),
          ),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5
            ..color = Colors.amber,
        );
      }
      if (programs.isEmpty && skeleton) {
        // Chargement en cours : trois blocs fantômes, sans texte, plutôt qu'un
        // « aucune donnée » qui s'affichait avant même d'avoir cherché.
        final fill = Paint()
          ..color = (isDark ? Colors.white : scheme.onSurface)
              .withValues(alpha: 0.06);
        var x = 8.0;
        for (final w in const [150.0, 110.0, 190.0]) {
          if (x >= size.width) break;
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(x, y, w, h),
              const Radius.circular(6),
            ),
            fill,
          );
          x += w + 6;
        }
      } else if (programs.isEmpty) {
        final emptyPainter = TextPainter(
          text: TextSpan(
            text: emptyLabel,
            style: const TextStyle(
              color: Color(0xFF8A93A6),
              fontSize: 12,
              fontStyle: FontStyle.italic,
            ),
          ),
          textDirection: textDirection,
        )..layout(maxWidth: (cullMax - cullMin).clamp(0.0, size.width));
        if (emptyPainter.width > 0) {
          emptyPainter.paint(
            canvas,
            Offset(8, y + (h - emptyPainter.height) / 2),
          );
        }
      }
    }

    // La ligne « maintenant » n'est PAS tracée ici.
    //
    // Une ligne = un canvas, donc ce tracé était répété 628 fois et s'interrompait
    // aux bords de chaque ligne : elle se lisait comme une suite de tirets sans
    // signification. Elle est désormais peinte une seule fois, par-dessus toute la
    // grille, dans `_NowLineOverlay`.
  }

  /// Rectangle à bordure pointillée, pour les blocs de trou.
  ///
  /// `Paint` n'a pas de style pointillé : on trace donc le chemin segment par
  /// segment. Le motif dit « il n'y a rien ici » sans se confondre avec les
  /// programmes voisins.
  void _drawDashedRect(Canvas canvas, RRect rect, Paint paint) {
    final path = Path()..addRRect(rect.deflate(0.5));
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final end = (distance + 4).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(distance, end), paint);
        distance = end + 3;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _EpgGridPainter old) {
    // La map n'est plus capturée : c'est [dataRevision] qui arbitre, et il est
    // déjà écouté via `repaint`. On ne compare donc plus l'identité d'une map
    // — deux painters successifs lisaient la même instance, et l'égalité
    // disait « rien à repeindre » alors que son contenu venait de changer.
    if (old.dataRevision != dataRevision) return true;
    return old.gridStartTime != gridStartTime ||
        old.scheme != scheme ||
        old.pixelsPerMinute != pixelsPerMinute ||
        old.viewportWidth != viewportWidth ||
        old.emptyLabel != emptyLabel ||
        old.skeleton != skeleton ||
        old.textDirection != textDirection ||
        old.channelIndex != channelIndex;
  }
}
