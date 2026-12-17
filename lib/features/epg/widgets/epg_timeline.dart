import 'package:material_ui/material_ui.dart';
import 'package:orbit_3d_flutter/features/epg/widgets/epg_timeline_controller.dart';

/// Pas d'étiquetage de la frise, en minutes, selon la densité d'affichage.
///
/// Une étiquette « HH:mm » en 12 px demande ~72 px d'air pour rester lisible :
/// 30 min tant que le zoom le permet (au zoom par défaut, 4 px/min, un repère
/// toutes les 30 min = 120 px), puis 60 et 120 min en dézoomant. L'ancienne
/// frise n'écrivait qu'une heure toutes les 2 h, quel que soit le zoom.
@visibleForTesting
int timelineLabelStepMinutes(double pixelsPerMinute) {
  const minLabelSpacingPx = 72.0;
  if (pixelsPerMinute * 30 >= minLabelSpacingPx) return 30;
  if (pixelsPerMinute * 60 >= minLabelSpacingPx) return 60;
  return 120;
}

/// Frise temporelle continue en haut de la grille EPG.
///
/// Peinte par un CustomPainter synchronisé avec le défilement horizontal de la
/// grille via [EpgTimelineController.gridOffset]. Le drag (scrubbing) applique
/// un défilement en temps réel sans `setState` : tout passe par des notifiers
/// (repaint ciblé via `repaint:`).
class EpgTimeline extends StatefulWidget {
  final EpgTimelineController controller;
  final double height;
  final ValueChanged<DateTime>? onTimeSelected;
  final ValueChanged<DateTime>? onScrub;

  /// Libellé de la pastille « maintenant » (ex. « Maintenant »), suivi de
  /// l'heure. `null` : seule la ligne et son point sont tracés.
  final String? nowLabel;

  const EpgTimeline({
    super.key,
    required this.controller,
    this.height = 48,
    this.onTimeSelected,
    this.onScrub,
    this.nowLabel,
  });

  @override
  State<EpgTimeline> createState() => _EpgTimelineState();
}

class _EpgTimelineState extends State<EpgTimeline> {
  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (details) {
        widget.onTimeSelected?.call(
          controller.pixelsToTime(
            controller.gridOffset.value + details.localPosition.dx,
          ),
        );
      },
      onHorizontalDragStart: (details) {
        widget.onScrub?.call(
          controller.pixelsToTime(
            controller.gridOffset.value + details.localPosition.dx,
          ),
        );
      },
      onHorizontalDragUpdate: (details) {
        widget.onScrub?.call(
          controller.pixelsToTime(
            controller.gridOffset.value + details.localPosition.dx,
          ),
        );
      },
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size(double.infinity, widget.height),
          painter: _EpgTimelinePainter(
            controller: controller,
            scheme: Theme.of(context).colorScheme,
            nowLabel: widget.nowLabel,
            repaint: Listenable.merge([
              controller.gridOffset,
              controller.now,
            ]),
          ),
        ),
      ),
    );
  }
}

class _EpgTimelinePainter extends CustomPainter {
  final EpgTimelineController controller;
  final ColorScheme scheme;
  final String? nowLabel;

  _EpgTimelinePainter({
    required this.controller,
    required this.scheme,
    this.nowLabel,
    super.repaint,
  });

  static const Color _nowColor = Color(0xFFFF5252);

  /// Fond de la pastille « Maintenant » : assez sombre pour porter du blanc
  /// (la teinte de la ligne, #FF5252, ne donne que ~3,3:1 avec du texte blanc).
  static const Color _pillColor = Color(0xFFD32F2F);

  @override
  void paint(Canvas canvas, Size size) {
    final isDark = scheme.brightness == Brightness.dark;
    final bg = Paint()
      ..color = isDark ? const Color(0xFF0D0E12) : scheme.surface;
    canvas.drawRect(Offset.zero & size, bg);

    final offset = controller.gridOffset.value;
    final ppm = controller.pixelsPerMinuteValue;
    final now = controller.now.value;
    final gridStart = controller.gridStartTimeValue;

    // Culling : repères dont le pixel absolu tombe dans le viewport + marge
    // d'une heure. La position écran d'un repère = pixel absolu - offset.
    final startPx = offset - 60 * ppm;
    final endPx = offset + size.width + 60 * ppm;

    final majorLine = Paint()
      ..color = isDark ? Colors.white24 : scheme.outlineVariant
      ..strokeWidth = 1;
    final minorLine = Paint()
      ..color =
          isDark ? Colors.white10 : scheme.outlineVariant.withValues(alpha: 0.5)
      ..strokeWidth = 0.5;

    // Pastille « Maintenant HH:mm » : calculée d'abord, pour que les libellés
    // qu'elle recouvrirait ne soient pas peints dessous.
    final nowAbs = controller.timeToPixels(now);
    final nowX = nowAbs - offset;
    TextPainter? pillText;
    Rect? pillRect;
    final label = nowLabel;
    if (label != null && nowAbs >= startPx && nowAbs <= endPx) {
      final hh = now.hour.toString().padLeft(2, '0');
      final mm = now.minute.toString().padLeft(2, '0');
      pillText = TextPainter(
        text: TextSpan(
          text: '$label $hh:$mm',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 12,
            fontWeight: FontWeight.bold,
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      final w = pillText.width + 16;
      final maxLeft = (size.width - w - 2).clamp(2.0, double.infinity);
      final left = (nowX - w / 2).clamp(2.0, maxLeft).toDouble();
      pillRect = Rect.fromLTWH(left, 3, w, pillText.height + 4);
    }

    // Repères toutes les 30 min ; seuls ceux multiples du pas d'étiquetage
    // (30 / 60 / 120 min selon le zoom) portent une heure.
    const unit = 30;
    final step = timelineLabelStepMinutes(ppm);
    final pxPerUnit = unit * ppm;
    final firstK = (startPx / pxPerUnit).floor();
    final lastK = (endPx / pxPerUnit).ceil();
    for (var k = firstK; k <= lastK; k++) {
      final minutes = k * unit;
      final x = minutes * ppm - offset;
      final isLabelled = minutes % step == 0;
      final isHour = minutes % 60 == 0;
      canvas.drawLine(
        Offset(x, size.height - (isHour ? 8 : 4)),
        Offset(x, size.height),
        isHour ? majorLine : minorLine,
      );
      if (!isLabelled) continue;

      final t = gridStart.add(Duration(minutes: minutes));
      final tp = TextPainter(
        text: TextSpan(
          text: '${t.hour.toString().padLeft(2, '0')}:'
              '${t.minute.toString().padLeft(2, '0')}',
          style: TextStyle(
            color: isDark
                ? (isHour ? Colors.white70 : Colors.white54)
                : scheme.onSurfaceVariant,
            fontSize: 12,
            fontWeight: isHour ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final labelRect = Rect.fromLTWH(x + 6, 4, tp.width, tp.height);
      if (pillRect != null && labelRect.inflate(4).overlaps(pillRect)) continue;
      tp.paint(canvas, labelRect.topLeft);
    }

    // Indicateur « maintenant » : trait + point, puis pastille par-dessus.
    if (nowAbs >= startPx && nowAbs <= endPx) {
      canvas.drawLine(
        Offset(nowX, 0),
        Offset(nowX, size.height),
        Paint()
          ..color = _nowColor
          ..strokeWidth = 2,
      );
      canvas.drawCircle(
        Offset(nowX, size.height - 4),
        4,
        Paint()..color = _nowColor,
      );
    }
    if (pillRect != null && pillText != null) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(pillRect, const Radius.circular(10)),
        Paint()..color = _pillColor,
      );
      pillText.paint(canvas, Offset(pillRect.left + 8, pillRect.top + 2));
    }
  }

  @override
  bool shouldRepaint(covariant _EpgTimelinePainter old) =>
      old.controller != controller ||
      old.scheme != scheme ||
      old.nowLabel != nowLabel ||
      old.controller.now.value != controller.now.value ||
      old.controller.gridOffset.value != controller.gridOffset.value;
}
