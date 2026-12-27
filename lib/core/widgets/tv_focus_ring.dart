import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_focus.dart';

/// Anneau de focus D-pad autour d'un enfant qui gère déjà son propre focus
/// (bouton, puce) : contrairement à [TvFocus], il n'ajoute aucun arrêt de
/// focus, il se contente d'entourer l'enfant tant qu'il (ou un de ses
/// descendants) a le focus et que le mode TV est actif.
///
/// La bordure est réservée en permanence (transparente) : le focus ne décale
/// donc pas la mise en page.
class TvFocusRing extends ConsumerStatefulWidget {
  const TvFocusRing({
    super.key,
    required this.child,
    this.borderRadius = 12,
    this.circular = false,
  });

  final Widget child;
  final double borderRadius;
  final bool circular;

  @override
  ConsumerState<TvFocusRing> createState() => _TvFocusRingState();
}

class _TvFocusRingState extends ConsumerState<TvFocusRing> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tvMode = ref.read(tvModeNotifierProvider);
    return ListenableBuilder(
      listenable: tvMode,
      builder: (context, _) {
        final show = _focused && tvMode.enabled;
        return Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onFocusChange: (focused) => setState(() => _focused = focused),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            decoration: BoxDecoration(
              shape: widget.circular ? BoxShape.circle : BoxShape.rectangle,
              borderRadius: widget.circular
                  ? null
                  : BorderRadius.circular(widget.borderRadius),
              border: Border.all(
                color: show ? scheme.primary : Colors.transparent,
                width: 3,
              ),
            ),
            child: widget.child,
          ),
        );
      },
    );
  }
}
