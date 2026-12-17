import 'package:material_ui/material_ui.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_focus.dart';

/// Ligne de liste activable à la télécommande, avec un cadre de focus bien
/// visible (les `ListTile` / `SwitchListTile` nus ne montrent presque rien au
/// D-pad, si bien qu'un OK pouvait basculer un réglage sans qu'on sache où
/// l'on était).
///
/// L'enfant ne reçoit pas le focus lui-même : la ligne le porte, et [onActivate]
/// remplace le `onTap` pour la télécommande (le tactile garde celui de
/// l'enfant).
class TvListRow extends StatelessWidget {
  const TvListRow({
    super.key,
    required this.child,
    this.onActivate,
    this.autofocus = false,
    this.focusNode,
    this.enabled = true,
  });

  final Widget child;
  final VoidCallback? onActivate;
  final bool autofocus;
  final FocusNode? focusNode;

  /// Hors d'état actif la ligne n'est plus atteignable au D-pad.
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    if (!enabled) return ExcludeFocus(child: child);
    final scheme = Theme.of(context).colorScheme;
    return TvFocus(
      autofocus: autofocus,
      focusNode: focusNode,
      onActivate: onActivate,
      enableTvEffects: false,
      child: Builder(
        builder: (context) {
          final focused = Focus.of(context).hasFocus;
          // `Material` et non `DecoratedBox` : un fond coloré au-dessus d'un
          // `ListTile` masque son encre et lève une assertion Flutter.
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
            child: Material(
              color: focused
                  ? scheme.primary.withValues(alpha: 0.12)
                  : Colors.transparent,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(
                  color: focused ? scheme.primary : Colors.transparent,
                  width: 2.5,
                ),
              ),
              child: ExcludeFocus(child: child),
            ),
          );
        },
      ),
    );
  }
}
