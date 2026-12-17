part of 'onboarding_screen.dart';

/// Dialog de sélection des filtres de catégories
class _CategoryFiltersDialog extends ConsumerStatefulWidget {
  const _CategoryFiltersDialog({
    required this.onSaved,
    required this.onSkip,
  });

  final VoidCallback onSaved;
  final VoidCallback onSkip;

  @override
  ConsumerState<_CategoryFiltersDialog> createState() =>
      _CategoryFiltersDialogState();
}

class _CategoryFiltersDialogState
    extends ConsumerState<_CategoryFiltersDialog> {
  final List<String> _allCategories = const [
    'Films',
    'Séries',
    'Sport',
    'Actualités',
    'Documentaires',
    'Enfants',
    'Musique',
    'Cinéma',
    'Divertissement',
    'Sciences',
    'Technologie',
    'Nature',
    'Histoire',
    'Culture',
    'Art',
  ];

  late List<String> _selectedCategories;
  late FocusNode _listFocus;
  int _focusedIndex = 0;

  @override
  void initState() {
    super.initState();
    _listFocus = FocusNode();
    _selectedCategories = [];
  }

  @override
  void dispose() {
    _listFocus.dispose();
    super.dispose();
  }

  void _toggleCategory(String category) {
    setState(() {
      if (_selectedCategories.contains(category)) {
        _selectedCategories.remove(category);
      } else {
        _selectedCategories.add(category);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return AlertDialog(
      backgroundColor: scheme.surfaceContainerHigh,
      title: Text(
        'Filtres de catégories',
        style: TextStyle(color: scheme.onSurface, fontSize: 18),
      ),
      content: SizedBox(
        width: 400,
        height: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Sélectionnez les catégories à afficher\n(les autres seront masquées)',
              style: TextStyle(
                color: scheme.onSurfaceVariant,
                fontSize: 13,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            Expanded(
              child: TvFocus(
                focusNode: _listFocus,
                autofocus: true,
                onKeyEvent: (node, event) {
                  if (event is! KeyDownEvent) return KeyEventResult.ignored;
                  if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
                    if (_focusedIndex < _allCategories.length - 1) {
                      setState(() => _focusedIndex++);
                    }
                    return KeyEventResult.handled;
                  }
                  if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
                    if (_focusedIndex > 0) {
                      setState(() => _focusedIndex--);
                    }
                    return KeyEventResult.handled;
                  }
                  if (event.logicalKey == LogicalKeyboardKey.enter ||
                      event.logicalKey == LogicalKeyboardKey.select ||
                      event.logicalKey == LogicalKeyboardKey.space ||
                      event.logicalKey == LogicalKeyboardKey.gameButtonA) {
                    if (_focusedIndex < _allCategories.length) {
                      _toggleCategory(_allCategories[_focusedIndex]);
                    }
                    return KeyEventResult.handled;
                  }
                  return KeyEventResult.ignored;
                },
                child: FocusTraversalGroup(
                  policy: OrderedTraversalPolicy(),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: _allCategories.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final category = _allCategories[index];
                      final isSelected = _selectedCategories.contains(category);
                      final isFocused = index == _focusedIndex;
                      return Focus(
                        onFocusChange: (hasFocus) {
                          if (hasFocus) setState(() => _focusedIndex = index);
                        },
                        child: TvFocus(
                          onActivate: () => _toggleCategory(category),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 150),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? scheme.primary.withValues(alpha: 0.2)
                                  : (isFocused
                                      ? scheme.surfaceContainerHighest
                                      : scheme.surfaceContainerLow),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: isSelected
                                    ? scheme.primary
                                    : (isFocused
                                        ? scheme.primary
                                        : scheme.outlineVariant),
                                width: isSelected ? 2 : (isFocused ? 2 : 1),
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  isSelected
                                      ? Icons.check_circle
                                      : Icons.radio_button_unchecked,
                                  color: isSelected
                                      ? scheme.primary
                                      : (isFocused
                                          ? scheme.primary
                                          : scheme.onSurfaceVariant),
                                  size: 24,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    category,
                                    style: TextStyle(
                                      color: scheme.onSurface,
                                      fontSize: 15,
                                      fontWeight: isSelected || isFocused
                                          ? FontWeight.w600
                                          : FontWeight.normal,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () {
                      setState(() => _selectedCategories.clear());
                    },
                    icon: const Icon(Icons.clear_all),
                    label: Text(AppLocalizations.of(context).deselectAllAction),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () {
                      setState(
                        () => _selectedCategories = List.from(_allCategories),
                      );
                    },
                    icon: const Icon(Icons.checklist),
                    label: Text(AppLocalizations.of(context).selectAllAction),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        FocusTraversalGroup(
          policy: OrderedTraversalPolicy(),
          child: Row(
            children: [
              Expanded(
                child: TvFocus(
                  autofocus: true,
                  onActivate: widget.onSkip,
                  child: TextButton(
                    onPressed: widget.onSkip,
                    child: Text(AppLocalizations.of(context).commonIgnore),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TvFocus(
                  onActivate: widget.onSaved,
                  child: FilledButton(
                    onPressed: widget.onSaved,
                    child: Text(AppLocalizations.of(context).profileSaveAction),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
