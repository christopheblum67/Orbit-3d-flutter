part of 'onboarding_screen.dart';

class _DeviceRow extends StatelessWidget {
  const _DeviceRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(icon, size: 20, color: scheme.primary),
          const SizedBox(width: 12),
          SizedBox(
            width: 110,
            child: Text(
              label,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Option focale (d-pad) : sélectionnable quand [onTap] n'est pas null.
class _FocusableOption extends StatefulWidget {
  const _FocusableOption({
    super.key,
    required this.child,
    this.onTap,
    required this.selected,
  });

  final Widget child;
  final VoidCallback? onTap;
  final bool selected;

  @override
  State<_FocusableOption> createState() => _FocusableOptionState();
}

class _FocusableOptionState extends State<_FocusableOption> {
  bool _focused = false;

  void _activate() {
    HapticFeedback.selectionClick();
    widget.onTap?.call();
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      canRequestFocus: widget.onTap != null,
      onFocusChange: (hasFocus) {
        if (hasFocus && widget.onTap != null) HapticFeedback.selectionClick();
        setState(() => _focused = hasFocus);
        if (hasFocus) {
          Scrollable.ensureVisible(context);
        }
      },
      onKeyEvent: (node, event) {
        if (widget.onTap == null) return KeyEventResult.ignored;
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
        onTap: widget.onTap == null ? null : _activate,
        child: AnimatedScale(
          scale: _focused ? 1.015 : 1,
          duration: const Duration(milliseconds: 160),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              boxShadow: _focused
                  ? [
                      BoxShadow(
                        color: Theme.of(context)
                            .colorScheme
                            .tertiary
                            .withValues(alpha: 0.35),
                        blurRadius: 18,
                        offset: const Offset(0, 6),
                      ),
                    ]
                  : null,
            ),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}
