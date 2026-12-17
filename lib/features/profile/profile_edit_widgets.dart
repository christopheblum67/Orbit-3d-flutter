part of 'profile_edit_screen.dart';

class _DiscardProfileDialog extends StatefulWidget {
  const _DiscardProfileDialog();

  @override
  State<_DiscardProfileDialog> createState() => _DiscardProfileDialogState();
}

class _DiscardProfileDialogState extends State<_DiscardProfileDialog> {
  final _cancelFocus = FocusNode();
  final _confirmFocus = FocusNode();

  @override
  void dispose() {
    _cancelFocus.dispose();
    _confirmFocus.dispose();
    super.dispose();
  }

  Widget _directionalButton({
    required FocusNode target,
    required Widget child,
  }) {
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (_, event) {
        if ((event is KeyDownEvent || event is KeyRepeatEvent) &&
            (event.logicalKey == LogicalKeyboardKey.arrowRight ||
                event.logicalKey == LogicalKeyboardKey.arrowLeft)) {
          target.requestFocus();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l.exitWithoutSaving),
      content: Text(l.profileDiscardHelp),
      actions: [
        _directionalButton(
          target: _confirmFocus,
          child: TextButton(
            focusNode: _cancelFocus,
            autofocus: true,
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l.cancel),
          ),
        ),
        _directionalButton(
          target: _cancelFocus,
          child: FilledButton(
            focusNode: _confirmFocus,
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            child: Text(l.profileLeave),
          ),
        ),
      ],
    );
  }
}

/// Puces focales du pad, sélectionnables
/// et navigables au d-pad avec retour haptique.
class _ProfileChoiceChip extends StatefulWidget {
  const _ProfileChoiceChip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.focusNode,
    this.onUp,
    this.compact = false,
    this.distinctFocusColor = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final FocusNode? focusNode;
  final VoidCallback? onUp;
  final bool compact;
  final bool distinctFocusColor;

  @override
  State<_ProfileChoiceChip> createState() => _ProfileChoiceChipState();
}

class _ProfileChoiceChipState extends State<_ProfileChoiceChip> {
  bool _focused = false;

  void _activate() {
    HapticFeedback.selectionClick();
    widget.onTap();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final distinctFocus = _focused && widget.distinctFocusColor;
    return Focus(
      focusNode: widget.focusNode,
      onFocusChange: (hasFocus) {
        if (hasFocus) HapticFeedback.selectionClick();
        setState(() => _focused = hasFocus);
      },
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.arrowUp &&
            widget.onUp != null) {
          widget.onUp!();
          return KeyEventResult.handled;
        }
        if (event is KeyDownEvent &&
            (event.logicalKey == LogicalKeyboardKey.select ||
                event.logicalKey == LogicalKeyboardKey.enter ||
                event.logicalKey == LogicalKeyboardKey.gameButtonA ||
                event.logicalKey == LogicalKeyboardKey.space)) {
          _activate();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: _activate,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOut,
          padding: widget.compact
              ? const EdgeInsets.symmetric(horizontal: 12, vertical: 8)
              : const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            color: distinctFocus
                ? TvPrimaryButton.amber
                : widget.selected || _focused
                    ? scheme.primaryContainer
                    : scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: distinctFocus
                  ? Colors.white
                  : widget.selected
                      ? scheme.primary
                      : _focused
                          ? scheme.tertiary
                          : scheme.outlineVariant,
              width: widget.selected ? 2 : (_focused ? 2 : 1),
            ),
            boxShadow: _focused
                ? [
                    BoxShadow(
                      color: (distinctFocus
                              ? TvPrimaryButton.amber
                              : scheme.tertiary)
                          .withValues(alpha: 0.35),
                      blurRadius: 14,
                      offset: const Offset(0, 5),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.selected) ...[
                Icon(
                  Icons.check_circle,
                  size: 17,
                  color: distinctFocus
                      ? Colors.black
                      : scheme.primary,
                ),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  widget.label,
                  style: TextStyle(
                    fontSize: widget.compact ? 13 : 13.5,
                    fontWeight: FontWeight.w700,
                    color: distinctFocus
                        ? Colors.black
                        : widget.selected || _focused
                            ? scheme.onPrimaryContainer
                            : scheme.onSurface,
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
