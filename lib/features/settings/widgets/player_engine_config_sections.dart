part of 'player_engine_config_sheet.dart';

class _TypeSection extends StatelessWidget {
  const _TypeSection({
    required this.type,
    required this.compact,
    required this.config,
    required this.onPrimary,
    required this.onFallback,
    required this.primaryFocusNode,
    required this.fallbackFocusNode,
    required this.dropdownItems,
    required this.buildTvDropdown,
    required this.getNextPrimaryFocus,
    required this.getPrevPrimaryFocus,
    required this.getNextFallbackFocus,
    required this.getPrevFallbackFocus,
    required this.getHorizontalFocus,
    required this.sidePanelFocus,
  });

  final PlaybackContentType type;
  final bool compact;
  final PlayerPerTypeConfig config;
  final ValueChanged<PlayerEngine> onPrimary;
  final ValueChanged<PlayerEngine> onFallback;
  final FocusNode primaryFocusNode;
  final FocusNode fallbackFocusNode;
  final List<DropdownMenuItem<PlayerEngine>> dropdownItems;
  final Widget Function({
    required FocusNode focusNode,
    required FocusNode nextFocusNode,
    required FocusNode prevFocusNode,
    required FocusNode? leftFocusNode,
    required FocusNode? rightFocusNode,
    required PlayerEngine value,
    required ValueChanged<PlayerEngine> onChanged,
    required List<DropdownMenuItem<PlayerEngine>> items,
  }) buildTvDropdown;
  final FocusNode Function(PlaybackContentType) getNextPrimaryFocus;
  final FocusNode Function(PlaybackContentType) getPrevPrimaryFocus;
  final FocusNode Function(PlaybackContentType) getNextFallbackFocus;
  final FocusNode Function(PlaybackContentType) getPrevFallbackFocus;
  final FocusNode Function(PlaybackContentType, bool) getHorizontalFocus;
  final FocusNode? sidePanelFocus;
  IconData get _icon => switch (type) {
        PlaybackContentType.live => Icons.live_tv,
        PlaybackContentType.vod => Icons.movie_outlined,
        PlaybackContentType.series => Icons.tv_outlined,
        PlaybackContentType.replay => Icons.replay,
      };

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isFirstColumn = PlaybackContentType.values.indexOf(type).isEven;
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final neighborOnLeft = isFirstColumn == isRtl;
    final outsideFocus = isFirstColumn ? null : sidePanelFocus;
    final blue = Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFF64B5F6)
        : const Color(0xFF1565C0);
    final orange = Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFFFFB74D)
        : const Color(0xFFA64E00);
    return Container(
      key: ValueKey('engine-type-${type.name}'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(AppConstants.radiusLg),
        border: Border.all(color: blue.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: blue),
                    ),
                    child: Icon(_icon, size: 16, color: blue),
                  ),
                  PositionedDirectional(
                    top: -1,
                    end: 1,
                    child: Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: orange,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 8),
              Expanded(
                  child: Text(
                switch (type) {
                  PlaybackContentType.live => 'Live',
                  PlaybackContentType.vod => 'VOD',
                  PlaybackContentType.series => l.series,
                  PlaybackContentType.replay => l.replay,
                },
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),),
            ],
          ),
          const SizedBox(height: 6),
          _EngineRow(
            label: l.primaryEngine,
            compact: compact,
            value: config.primary,
            onChanged: onPrimary,
            focusNode: primaryFocusNode,
            nextFocusNode: getNextPrimaryFocus(type),
            prevFocusNode: getPrevPrimaryFocus(type),
            leftFocusNode:
                neighborOnLeft ? getHorizontalFocus(type, false) : outsideFocus,
            rightFocusNode:
                neighborOnLeft ? outsideFocus : getHorizontalFocus(type, false),
            dropdownItems: dropdownItems,
            buildTvDropdown: buildTvDropdown,
          ),
          _EngineRow(
            label: l.fallbackEngine,
            compact: compact,
            value: config.fallback,
            onChanged: onFallback,
            focusNode: fallbackFocusNode,
            nextFocusNode: getNextFallbackFocus(type),
            prevFocusNode: getPrevFallbackFocus(type),
            leftFocusNode:
                neighborOnLeft ? getHorizontalFocus(type, true) : outsideFocus,
            rightFocusNode:
                neighborOnLeft ? outsideFocus : getHorizontalFocus(type, true),
            dropdownItems: dropdownItems,
            buildTvDropdown: buildTvDropdown,
          ),
        ],
      ),
    );
  }
}

class _EngineRow extends StatelessWidget {
  const _EngineRow({
    required this.label,
    required this.compact,
    required this.value,
    required this.onChanged,
    required this.focusNode,
    required this.nextFocusNode,
    required this.prevFocusNode,
    required this.leftFocusNode,
    required this.rightFocusNode,
    required this.dropdownItems,
    required this.buildTvDropdown,
  });

  final String label;
  final bool compact;
  final PlayerEngine value;
  final ValueChanged<PlayerEngine> onChanged;
  final FocusNode focusNode;
  final FocusNode nextFocusNode;
  final FocusNode prevFocusNode;
  final FocusNode? leftFocusNode;
  final FocusNode? rightFocusNode;
  final List<DropdownMenuItem<PlayerEngine>> dropdownItems;
  final Widget Function({
    required FocusNode focusNode,
    required FocusNode nextFocusNode,
    required FocusNode prevFocusNode,
    required FocusNode? leftFocusNode,
    required FocusNode? rightFocusNode,
    required PlayerEngine value,
    required ValueChanged<PlayerEngine> onChanged,
    required List<DropdownMenuItem<PlayerEngine>> items,
  }) buildTvDropdown;

  @override
  Widget build(BuildContext context) {
    final title = Text(
      label,
      style: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w600,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
    final dropdown = Align(
      alignment: AlignmentDirectional.centerStart,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 132),
        child: buildTvDropdown(
          focusNode: focusNode,
          nextFocusNode: nextFocusNode,
          prevFocusNode: prevFocusNode,
          leftFocusNode: leftFocusNode,
          rightFocusNode: rightFocusNode,
          value: value,
          onChanged: onChanged,
          items: dropdownItems,
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: compact
          ? Row(
              children: [
                Expanded(flex: 4, child: title),
                const SizedBox(width: 4),
                Expanded(flex: 6, child: dropdown),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [title, dropdown],
            ),
    );
  }
}

class _FocusHalo extends StatelessWidget {
  const _FocusHalo({required this.focusNode, required this.child});

  final FocusNode focusNode;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return AnimatedBuilder(
      animation: focusNode,
      child: child,
      builder: (context, child) {
        final focused = focusNode.hasFocus;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: focused ? color : Colors.transparent,
              width: 2,
            ),
            boxShadow: focused
                ? [
                    BoxShadow(
                      color: color.withValues(alpha: 0.6),
                      blurRadius: 12,
                      spreadRadius: 1,
                    ),
                  ]
                : null,
          ),
          child: child,
        );
      },
    );
  }
}
