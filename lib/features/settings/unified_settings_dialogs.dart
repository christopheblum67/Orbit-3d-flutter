part of 'unified_settings_screen.dart';

class _CombinedSettingsDialog extends StatefulWidget {
  const _CombinedSettingsDialog();

  @override
  State<_CombinedSettingsDialog> createState() =>
      _CombinedSettingsDialogState();
}

class _CombinedSettingsDialogState extends State<_CombinedSettingsDialog>
    with SingleTickerProviderStateMixin {
  late final TabController _controller;
  final _tabs = List.generate(4, (index) => FocusNode());
  late final Set<int> _visitedTabs;

  @override
  void initState() {
    super.initState();
    _visitedTabs = {0};
    _controller = TabController(
      length: _tabs.length,
      vsync: this,
    );
    _controller.addListener(_onTabChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _tabs[0].requestFocus();
    });
  }

  void _onTabChanged() {
    if (mounted) {
      setState(() => _visitedTabs.add(_controller.index));
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onTabChanged);
    _controller.dispose();
    for (final node in _tabs) {
      node.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final labels = [
      l.sectionAccessibility,
      l.settingsCategoryFilters,
      l.audioAndNightFocus,
      l.sectionMemory,
    ];
    const panels = [
      SingleChildScrollView(child: _AccessibilityOptions()),
      CategoryFilterScreen(embedded: true),
      SingleChildScrollView(child: _AudioOptions()),
      SingleChildScrollView(child: MemorySettingsPanel()),
    ];
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      child: SizedBox(
        width: 640,
        height: MediaQuery.sizeOf(context).height * 0.88,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
              child: Row(children: [
                Expanded(
                  child: Text(l.settingsTitle,
                      style: Theme.of(context).textTheme.titleMedium,),
                ),
                IconButton(
                  tooltip: l.close,
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: () => Navigator.pop(context),
                ),
              ],),
            ),
            TabBar(
              controller: _controller,
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              labelStyle: const TextStyle(fontSize: 12),
              tabs: [
                for (var index = 0; index < labels.length; index++)
                  Focus(
                    focusNode: _tabs[index],
                    onFocusChange: (focused) {
                      if (focused) {
                        if (_controller.index != index) {
                          _controller.animateTo(index);
                        }
                        final target = _tabs[index].context;
                        if (target != null) {
                          Scrollable.ensureVisible(target);
                        }
                      }
                    },
                    onKeyEvent: (node, event) {
                      if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
                        return KeyEventResult.ignored;
                      }
                      final direction =
                          event.logicalKey == LogicalKeyboardKey.arrowRight
                              ? 1
                              : event.logicalKey == LogicalKeyboardKey.arrowLeft
                                  ? -1
                                  : 0;
                      final rtl =
                          Directionality.of(context) == TextDirection.rtl;
                      final next = index + (rtl ? -direction : direction);
                      if (direction == 0 || next < 0 || next >= _tabs.length) {
                        return KeyEventResult.ignored;
                      }
                      _tabs[next].requestFocus();
                      return KeyEventResult.handled;
                    },
                    child: AnimatedBuilder(
                      animation: _tabs[index],
                      builder: (context, child) => DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(8),
                          border: _tabs[index].hasFocus
                              ? Border.all(
                                  color: Theme.of(context).colorScheme.primary,)
                              : null,
                        ),
                        child: child,
                      ),
                      child: Tab(text: labels[index]),
                    ),
                  ),
              ],
            ),
            Expanded(
              child: FocusTraversalGroup(
                policy: ReadingOrderTraversalPolicy(),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: IndexedStack(
                    index: _controller.index,
                    children: [
                      for (var index = 0; index < panels.length; index++)
                        ExcludeFocus(
                          excluding: index != _controller.index,
                          child: _visitedTabs.contains(index)
                              ? panels[index]
                              : const SizedBox.shrink(),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _showSettingsDialog(
  BuildContext context, {
  required String title,
  required Widget child,
  bool compact = false,
}) {
  return showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      insetPadding: compact
          ? const EdgeInsets.symmetric(horizontal: 16, vertical: 12)
          : null,
      contentPadding: compact ? const EdgeInsets.fromLTRB(16, 8, 16, 0) : null,
      title: Text(
        title,
        style: compact ? Theme.of(context).textTheme.titleMedium : null,
      ),
      content: SizedBox(
        width: compact ? 320 : 520,
        child: FocusTraversalGroup(
          policy: ReadingOrderTraversalPolicy(),
          child: SingleChildScrollView(child: child),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(AppLocalizations.of(context).close),
        ),
      ],
    ),
  );
}

class _SettingsToggle extends StatelessWidget {
  const _SettingsToggle({
    required this.title,
    required this.value,
    required this.onChanged,
    this.checkbox = false,
  });

  final String title;
  final bool value;
  final ValueChanged<bool> onChanged;
  final bool checkbox;

  @override
  Widget build(BuildContext context) {
    return TvFocus(
      onActivate: () => onChanged(!value),
      onFocusChange: (focused) {
        if (focused) {
          Scrollable.ensureVisible(
            context,
            duration: const Duration(milliseconds: 180),
            alignment: 0.5,
          );
        }
      },
      child: ExcludeFocus(
        child: checkbox
            ? CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                visualDensity: VisualDensity.compact,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(title, style: const TextStyle(fontSize: 12)),
                value: value,
                onChanged: (v) {
                  if (v != null) onChanged(v);
                },
              )
            : SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(title),
                value: value,
                onChanged: onChanged,
              ),
      ),
    );
  }
}

class _AudioOptions extends ConsumerWidget {
  const _AudioOptions();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final s = ref.watch(advancedSettingsProvider);
    final n = ref.read(advancedSettingsProvider.notifier);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SettingsToggle(
          title: l.nightFocusEnable,
          value: s.nightFocusEnabled,
          onChanged: n.setNightFocus,
          checkbox: true,
        ),
        _SettingsToggle(
          title: l.dialogueBoost,
          value: s.nightFocusDialogueBoost,
          onChanged: n.setNightFocusDialogueBoost,
          checkbox: true,
        ),
        _SettingsToggle(
          title: l.bassKiller,
          value: s.nightFocusBassKiller,
          onChanged: n.setNightFocusBassKiller,
          checkbox: true,
        ),
        _SettingsToggle(
          title: l.audioShift,
          value: s.nightFocusAudioShiftMs != 0,
          onChanged: (value) => n.setNightFocusAudioShiftMs(value ? 50 : 0),
          checkbox: true,
        ),
        if (s.nightFocusAudioShiftMs != 0)
          TextButton.icon(
            onPressed: () => _showAvSyncDialog(context, ref),
            icon: const Icon(Icons.timer_outlined),
            label: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l.manualAvCalibration),
                Text(l.manualAvCalibrationSubtitle(s.nightFocusAudioShiftMs)),
              ],
            ),
          ),
        _SettingsToggle(
          title: l.volumeNormalization,
          value: s.nightFocusVolumeNormalization,
          onChanged: n.setNightFocusVolumeNormalization,
          checkbox: true,
        ),
        Builder(
          builder: (buttonContext) => TvFocus(
            onActivate: () => showAudioControlsSheet(buttonContext),
            onFocusChange: (focused) {
              if (focused) {
                Scrollable.ensureVisible(
                  buttonContext,
                  duration: const Duration(milliseconds: 180),
                  alignment: 1,
                );
              }
            },
            child: ExcludeFocus(
              child: TextButton.icon(
                onPressed: () => showAudioControlsSheet(buttonContext),
                icon: const Icon(Icons.equalizer),
                label: Text(l.audioAndNightFocus),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

Future<void> _showAvSyncDialog(BuildContext context, WidgetRef ref) async {
  final n = ref.read(advancedSettingsProvider.notifier);
  final l = AppLocalizations.of(context);
  var value = ref.read(advancedSettingsProvider).nightFocusAudioShiftMs;
  var limit = value.abs() > 2000 ? ((value.abs() + 49) ~/ 50) * 50 : 2000;
  await showDialog(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        void updateValue(int next) {
          setState(() {
            value = next;
            if (value.abs() >= limit) limit = value.abs() + 500;
          });
        }

        return AlertDialog(
          title: Text(l.avSyncDialogTitle),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l.avSyncDialogHint),
                const SizedBox(height: 8),
                Text(l.audioSyncLimitations,
                    style: Theme.of(ctx).textTheme.bodySmall,),
                const SizedBox(height: 12),
                Text(
                    '${l.avSyncDialogLabel} : ${value >= 0 ? "+" : ""}$value ms',),
                TvFocus(
                  autofocus: true,
                  onKeyEvent: (node, event) {
                    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
                      return KeyEventResult.ignored;
                    }
                    final key = event.logicalKey;
                    if (key == LogicalKeyboardKey.arrowLeft ||
                        key == LogicalKeyboardKey.arrowRight) {
                      final right = key == LogicalKeyboardKey.arrowRight;
                      final increase = right ==
                          (Directionality.of(ctx) == TextDirection.ltr);
                      updateValue(value + (increase ? 50 : -50));
                      return KeyEventResult.handled;
                    }
                    if (key == LogicalKeyboardKey.arrowDown ||
                        key == LogicalKeyboardKey.select ||
                        key == LogicalKeyboardKey.enter) {
                      node.nextFocus();
                      return KeyEventResult.handled;
                    }
                    return KeyEventResult.ignored;
                  },
                  child: ExcludeFocus(
                    child: SliderTheme(
                      data: SliderTheme.of(ctx).copyWith(
                        tickMarkShape: SliderTickMarkShape.noTickMark,
                      ),
                      child: Slider(
                        value: value.toDouble(),
                        min: -limit.toDouble(),
                        max: limit.toDouble(),
                        divisions: limit ~/ 25,
                        label: '$value ms',
                        onChanged: (v) => updateValue(v.round()),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(l.cancel),
            ),
            FilledButton(
              onPressed: () {
                n.setNightFocusAudioShiftMs(value);
                Navigator.pop(ctx);
              },
              child: Text(l.apply),
            ),
          ],
        );
      },
    ),
  );
}

/// ─── AVANCÉ ──────────────────────────────────────────────────────
class _AdvancedSection {
  static List<_SettingsGroup> groups(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    return [
      _SettingsGroup(title: l.sectionDiagnostics, children: [
        _PlayerAudioSection.engineTile(context),
        _AccountSection.cloudBackupTile(context, ref),
        if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
          _NavTile(
            icon: Icons.system_update_alt,
            iconAsset: 'assets/icons/settings-update.png',
            title: l.updateTitle,
            onTap: () => showUpdateDialog(context),
          ),
        _AccountSection.deviceProfileTile(context),
      ],),
    ];
  }

  static _SettingsGroup applicationGroup(BuildContext context) {
    final l = AppLocalizations.of(context);
    return _SettingsGroup(title: l.sectionApplication, children: [
      _PlayerAudioSection.combinedTile(context),
      _NavTile(
        icon: Icons.contact_support_outlined,
        iconAsset: 'assets/icons/settings-contact.png',
        title: l.legalNotice,
        onTap: () => showDialog<void>(
          context: context,
          builder: (dialogContext) => ReadmeContactDialog(
            onLegal: () {
              Navigator.pop(dialogContext);
              context.go('/legal?flow=settings');
            },
          ),
        ),
      ),
    ],);
  }

  static _SettingsGroup sensitiveGroup(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    return _SettingsGroup(
      title: l.sectionSensitive,
      danger: true,
      children: [
        _NavTile(
          icon: Icons.restart_alt_outlined,
          iconAsset: 'assets/icons/settings-reset.png',
          title: l.resetApp,
          danger: true,
          onTap: () => _factoryReset(context, ref),
        ),
        const _AdvancedEntry(),
      ],
    );
  }

  static Future<void> _factoryReset(BuildContext context, WidgetRef ref) async {
    final l = AppLocalizations.of(context);

    final cancelFocus = FocusNode();
    final confirmFocus = FocusNode();

    void requestFocus(FocusNode focus) {
      if (context.mounted) {
        FocusScope.of(context).requestFocus(focus);
      }
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(l.resetAppDialogTitle),
        content: Text(l.resetAppDialogBody),
        actions: [
          Focus(
            focusNode: cancelFocus,
            onKeyEvent: (node, event) {
              if (event is KeyDownEvent &&
                  (event.logicalKey == LogicalKeyboardKey.enter ||
                      event.logicalKey == LogicalKeyboardKey.select ||
                      event.logicalKey == LogicalKeyboardKey.gameButtonA)) {
                Navigator.pop(ctx);
                return KeyEventResult.handled;
              }
              if (event is KeyDownEvent &&
                  (event.logicalKey == LogicalKeyboardKey.arrowRight ||
                      event.logicalKey == LogicalKeyboardKey.arrowLeft)) {
                requestFocus(confirmFocus);
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: TextButton(
              autofocus: true,
              onPressed: () => Navigator.pop(ctx),
              child: Text(l.cancel),
            ),
          ),
          Focus(
            focusNode: confirmFocus,
            onKeyEvent: (node, event) {
              if (event is KeyDownEvent &&
                  (event.logicalKey == LogicalKeyboardKey.enter ||
                      event.logicalKey == LogicalKeyboardKey.select ||
                      event.logicalKey == LogicalKeyboardKey.gameButtonA)) {
                Navigator.pop(ctx);
                unawaited(_performFactoryReset(context, ref));
                return KeyEventResult.handled;
              }
              if (event is KeyDownEvent &&
                  (event.logicalKey == LogicalKeyboardKey.arrowRight ||
                      event.logicalKey == LogicalKeyboardKey.arrowLeft)) {
                requestFocus(cancelFocus);
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: FilledButton.tonal(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.errorContainer,
                foregroundColor: Theme.of(context).colorScheme.onErrorContainer,
              ),
              onPressed: () async {
                Navigator.pop(ctx);
                await _performFactoryReset(context, ref);
              },
              child: Text(l.resetAppDialogConfirm),
            ),
          ),
        ],
      ),
    );

    cancelFocus.dispose();
    confirmFocus.dispose();
  }

  static Future<void> _performFactoryReset(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final l = AppLocalizations.of(context);
    try {
      // Only local activity boxes are reset; connection and stream data remain.
      for (final name in ['history', 'recently_watched', 'search_history']) {
        if (!Hive.isBoxOpen(name)) await Hive.openBox<dynamic>(name);
        await HiveSync.writeAsync(name, (box) => box.clear());
      }
      PaintingBinding.instance.imageCache.clearLiveImages();
      PaintingBinding.instance.imageCache.clear();
      if (context.mounted) {
        ref.invalidate(recentlyWatchedProvider);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l.resetCompleted)),
        );
        context.go('/onboarding');
      }
    } catch (error, stack) {
      FlutterError.reportError(FlutterErrorDetails(
        exception: error,
        stack: stack,
        context: ErrorDescription('réinitialisation de l’application'),
      ),);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l.resetFailed)),
        );
      }
    }
  }
}

class _AccessibilityOptions extends ConsumerWidget {
  const _AccessibilityOptions();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final s = ref.watch(advancedSettingsProvider);
    final n = ref.read(advancedSettingsProvider.notifier);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _SettingsToggle(
          title: l.highContrast,
          value: s.highContrast,
          onChanged: n.setHighContrast,
          checkbox: true,
        ),
        _SettingsToggle(
          title: l.dpadNavigation,
          value: s.dpadNavigation,
          onChanged: n.setDpadNavigation,
          checkbox: true,
        ),
        _SettingsToggle(
          title: l.fontSize,
          value: s.fontSizeScale > 1,
          onChanged: (value) => n.setFontSizeScale(value ? 1.3 : 1),
          checkbox: true,
        ),
        const Divider(),
        const SizedBox(height: 16),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Text(
            l.tabNetwork,
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        const SizedBox(height: 8),
        const _DnsProviderTile(),
      ],
    );
  }
}

/// Porte d'entrée des réglages sensibles.
///
/// Entrée discrète, protégée par le code des réglages avancés.
class _AdvancedEntry extends StatelessWidget {
  const _AdvancedEntry();

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final size =
        _SettingsSizingScope.of(context)?.diameter.clamp(16.0, 60.0) ?? 60.0;
    return Semantics(
      button: true,
      label: l.advancedHiddenHint,
      child: TvFocus(
        enableTvEffects: false,
        onActivate: () => _open(context),
        onLongPress: () => _open(context),
        child: Builder(
          builder: (context) {
            final focused = Focus.of(context).hasFocus;
            return InkWell(
              canRequestFocus: false,
              onLongPress: () => _open(context),
              onTap: () => _open(context),
              child: Align(
                alignment: Alignment.topCenter,
                child: Container(
                  key: const ValueKey('hidden-advanced-entry'),
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  width: size,
                  height: size,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: focused
                        ? scheme.primary.withValues(alpha: 0.04)
                        : Colors.transparent,
                    border: focused
                        ? Border.all(
                            color: scheme.primary.withValues(alpha: 0.2),
                          )
                        : null,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _open(BuildContext context) async {
    if (await requestAdvancedAccess(context) && context.mounted) {
      await context.push('/settings/advanced');
    }
  }
}
