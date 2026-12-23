import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_focus.dart';

/// Champ de formulaire utilisable à la télécommande.
///
/// En mode D-pad, le champ reste en lecture seule tant que l'utilisateur
/// n'a pas appuyé sur OK : le clavier à l'écran ne capte donc pas les
/// flèches et le formulaire se parcourt dans les quatre directions. En
/// saisie, haut et bas quittent le champ (comme [DpadSearchField]).
class DpadFormField extends ConsumerStatefulWidget {
  const DpadFormField({
    super.key,
    required this.controller,
    required this.label,
    this.keyboardType,
    this.inputFormatters,
    this.errorText,
    this.obscureText = false,
    this.textInputAction = TextInputAction.next,
    this.onChanged,
    this.onSubmitted,
    this.autofocus = false,
  });

  final TextEditingController controller;
  final String label;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final String? errorText;
  final bool obscureText;
  final TextInputAction textInputAction;
  final ValueChanged<String>? onChanged;

  /// Validation du clavier (touche « Suivant » ou « Terminé »).
  final ValueChanged<String>? onSubmitted;
  final bool autofocus;

  @override
  ConsumerState<DpadFormField> createState() => _DpadFormFieldState();
}

class _DpadFormFieldState extends ConsumerState<DpadFormField> {
  final FocusNode _focus = FocusNode();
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
    _focus.dispose();
    super.dispose();
  }

  void _onFocusChange() {
    if (!_focus.hasFocus && _editing) setState(() => _editing = false);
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
        node.focusInDirection(direction);
        return KeyEventResult.handled;
      }
    } else if (key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowUp) {
      setState(() => _editing = false);
      node.focusInDirection(
        key == LogicalKeyboardKey.arrowDown
            ? TraversalDirection.down
            : TraversalDirection.up,
      );
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _startEditing() {
    if (_editing) return;
    setState(() => _editing = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _editing && _focus.hasFocus) {
        SystemChannels.textInput.invokeMethod<void>('TextInput.show');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: ref.read(tvModeNotifierProvider),
      builder: (context, _) {
        final dpad = ref.read(tvModeNotifierProvider).enabled;
        return TextField(
          controller: widget.controller,
          focusNode: _focus,
          autofocus: widget.autofocus,
          readOnly: dpad && !_editing,
          keyboardType: widget.keyboardType,
          inputFormatters: widget.inputFormatters,
          obscureText: widget.obscureText,
          textInputAction: widget.textInputAction,
          onChanged: widget.onChanged,
          onTap: _startEditing,
          onEditingComplete: () {
            setState(() => _editing = false);
            widget.onSubmitted?.call(widget.controller.text);
            if (widget.textInputAction == TextInputAction.next) {
              FocusScope.of(context).nextFocus();
            } else {
              _focus.unfocus();
            }
          },
          decoration: InputDecoration(
            labelText: widget.label,
            errorText: widget.errorText,
            border: const OutlineInputBorder(),
            focusedBorder: OutlineInputBorder(
              borderSide: BorderSide(color: scheme.primary, width: 3),
            ),
          ),
        );
      },
    );
  }
}
