import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_focus.dart';

/// Champ de recherche compact, utilisable à la télécommande.
///
/// En mode D-pad, le champ reste en lecture seule tant que l'utilisateur
/// n'a pas appuyé sur OK : le clavier à l'écran ne capte donc pas les
/// flèches et la navigation peut le quitter dans les quatre directions.
class DpadSearchField extends ConsumerStatefulWidget {
  const DpadSearchField({
    super.key,
    required this.controller,
    required this.hint,
    required this.onChanged,
    this.autofocus = false,
    this.onNavigateDown,
    this.onEditStart,
    this.onEditingChanged,
    this.onSubmitted,
    this.focusNode,
  });

  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;
  final bool autofocus;

  /// Remplace la flèche bas lorsque le champ est ciblé : l'écran peut y diriger
  /// le focus vers une liste de propositions avant la grille.
  final VoidCallback? onNavigateDown;

  /// Appelé quand l'utilisateur commence à saisir (OK à la télécommande ou
  /// appui) : de quoi préparer la recherche pendant qu'il tape.
  final VoidCallback? onEditStart;

  /// Le champ entre (`true`) ou sort (`false`) du mode saisie.
  final ValueChanged<bool>? onEditingChanged;

  /// Validation du clavier (touche « Rechercher »).
  final ValueChanged<String>? onSubmitted;

  /// Focus fourni par l'écran (par exemple pour le rendre après un choix dans
  /// une liste de propositions) ; il n'est pas libéré par le champ.
  final FocusNode? focusNode;

  @override
  ConsumerState<DpadSearchField> createState() => _DpadSearchFieldState();
}

class _DpadSearchFieldState extends ConsumerState<DpadSearchField> {
  late final FocusNode _focus = widget.focusNode ?? FocusNode();
  bool _editing = false;

  @override
  void initState() {
    super.initState();
    _focus.onKeyEvent = _onKey;
    _focus.addListener(_onFocusChange);
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocusChange);
    if (widget.focusNode == null) _focus.dispose();
    super.dispose();
  }

  void _setEditing(bool editing) {
    if (_editing == editing) return;
    setState(() => _editing = editing);
    widget.onEditingChanged?.call(editing);
  }

  void _onFocusChange() {
    if (!_focus.hasFocus && _editing) _setEditing(false);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (!ref.read(tvModeNotifierProvider).enabled) {
      return KeyEventResult.ignored;
    }
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (!_editing) {
      if (key == LogicalKeyboardKey.select ||
          key == LogicalKeyboardKey.enter ||
          key == LogicalKeyboardKey.gameButtonA) {
        _startEditing();
        return KeyEventResult.handled;
      }
      final direction = switch (key) {
        LogicalKeyboardKey.arrowUp => TraversalDirection.up,
        LogicalKeyboardKey.arrowDown => TraversalDirection.down,
        LogicalKeyboardKey.arrowLeft => TraversalDirection.left,
        LogicalKeyboardKey.arrowRight => TraversalDirection.right,
        _ => null,
      };
      if (direction != null) {
        if (direction == TraversalDirection.down &&
            widget.onNavigateDown != null) {
          widget.onNavigateDown!();
        } else {
          node.focusInDirection(direction);
        }
        return KeyEventResult.handled;
      }
    } else if (key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowUp) {
      _setEditing(false);
      if (key == LogicalKeyboardKey.arrowDown &&
          widget.onNavigateDown != null) {
        widget.onNavigateDown!();
      } else {
        node.focusInDirection(
          key == LogicalKeyboardKey.arrowDown
              ? TraversalDirection.down
              : TraversalDirection.up,
        );
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _startEditing() {
    if (_editing) return;
    _setEditing(true);
    widget.onEditStart?.call();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _editing && _focus.hasFocus) {
        SystemChannels.textInput.invokeMethod<void>('TextInput.show');
      }
    });
  }

  void _clear() {
    widget.controller.clear();
    widget.onChanged('');
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: Listenable.merge([
        ref.read(tvModeNotifierProvider),
        widget.controller,
      ]),
      builder: (context, _) {
        final dpad = ref.read(tvModeNotifierProvider).enabled;
        return TextField(
          controller: widget.controller,
          focusNode: _focus,
          autofocus: widget.autofocus,
          readOnly: dpad && !_editing,
          onChanged: widget.onChanged,
          onTap: () {
            _startEditing();
          },
          onEditingComplete: () {
            _setEditing(false);
            widget.onSubmitted?.call(widget.controller.text);
            FocusScope.of(context).nextFocus();
          },
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
          decoration: InputDecoration(
            hintText: widget.hint,
            hintStyle: TextStyle(
              color: scheme.onSurfaceVariant,
              fontSize: 13,
            ),
            prefixIcon: const Icon(Icons.search, size: 20),
            prefixIconColor: WidgetStateColor.resolveWith(
              (states) => states.contains(WidgetState.focused)
                  ? scheme.primary
                  : scheme.onSurfaceVariant,
            ),
            // Vider à la main (tactile, souris) ; à la télécommande le champ se
            // vide tout seul après usage et le bouton ne prend pas le focus.
            suffixIcon: widget.controller.text.isEmpty
                ? null
                : ExcludeFocus(
                    excluding: dpad,
                    child: IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      tooltip:
                          MaterialLocalizations.of(context).clearButtonTooltip,
                      onPressed: _clear,
                    ),
                  ),
            isDense: true,
            filled: true,
            fillColor: scheme.surfaceContainerHighest,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide.none,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: scheme.primary, width: 2),
            ),
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          ),
        );
      },
    );
  }
}
