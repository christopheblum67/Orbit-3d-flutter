part of 'unified_settings_screen.dart';

class _SettingsSizing {
  const _SettingsSizing(this.diameter, this.fontSize);

  final double diameter;
  final double fontSize;
  static const gap = 4.0;

  static _SettingsSizing forViewport(
    BuildContext context,
    BoxConstraints viewport,
    List<List<_SettingsGroup>> rows,
  ) {
    double textHeight(String text, TextStyle style, double width) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout(maxWidth: width.clamp(1.0, double.infinity));
      final height = painter.height;
      painter.dispose();
      return height;
    }

    final width = (viewport.maxWidth - 16).clamp(1.0, double.infinity);
    double rowLabels(
        List<Widget> tiles, double rowWidth, TextStyle labelStyle,) {
      final cellWidth = (rowWidth - gap * (tiles.length - 1)) / tiles.length;
      var height = 0.0;
      for (final tile in tiles.whereType<_NavTile>()) {
        final tileHeight = textHeight(tile.title, labelStyle, cellWidth - 6);
        if (tileHeight > height) height = tileHeight;
      }
      return height;
    }

    double reservedFor(double fontSize) {
      final labelStyle = Theme.of(context).textTheme.bodyMedium!.merge(
            TextStyle(fontSize: fontSize, fontWeight: FontWeight.w700),
          );
      final headingStyle = labelStyle.copyWith(letterSpacing: 0.8);
      var reserved = 28.0 + gap * 2 + 3 * 6.0;
      for (final row in rows) {
        final groupWidth = (width - gap * (row.length - 1)) / row.length;
        var rowHeight = 0.0;
        for (final group in row) {
          final groupHeight = textHeight(
                group.title.toUpperCase(),
                headingStyle,
                groupWidth - 16,
              ) +
              11 +
              rowLabels(group.children, groupWidth - 8, labelStyle);
          if (groupHeight > rowHeight) rowHeight = groupHeight;
        }
        reserved += rowHeight;
      }
      return reserved;
    }

    var fontSize = (viewport.maxHeight * 0.027).clamp(8.0, 30.0);
    var reserved = reservedFor(fontSize);
    while (fontSize > 8 && reserved + 72 > viewport.maxHeight) {
      fontSize -= 0.5;
      reserved = reservedFor(fontSize);
    }
    final diameter =
        ((viewport.maxHeight - reserved) / 3).clamp(16.0, double.infinity);
    return _SettingsSizing(diameter, fontSize);
  }
}

class _SettingsSizingScope extends InheritedWidget {
  const _SettingsSizingScope({required this.sizing, required super.child});

  final _SettingsSizing? sizing;

  static _SettingsSizing? of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<_SettingsSizingScope>()
      ?.sizing;

  @override
  bool updateShouldNotify(_SettingsSizingScope oldWidget) =>
      sizing?.diameter != oldWidget.sizing?.diameter ||
      sizing?.fontSize != oldWidget.sizing?.fontSize;
}

class _SettingsGroup extends StatelessWidget {
  const _SettingsGroup({
    required this.title,
    required this.children,
    this.danger = false,
  });

  final String title;
  final List<Widget> children;

  /// Zone des actions destructives : cadre et titre teintés en rouge.
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final sizing = _SettingsSizingScope.of(context);
    final compact = sizing != null;
    final scheme = Theme.of(context).colorScheme;
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsSectionTitle(
          title,
          fontSize: sizing?.fontSize ?? 15.6,
          color: danger ? scheme.error : null,
          padding: compact
              ? const EdgeInsets.fromLTRB(4, 4, 4, 3)
              : const EdgeInsets.fromLTRB(4, 16, 4, 8),
        ),
        _SettingsGrid(children: children),
      ],
    );
    if (children.length < 2 && !danger) return content;
    return DecoratedBox(
      key: ValueKey('settings-group-$title'),
      decoration: BoxDecoration(
        color: danger ? scheme.error.withValues(alpha: 0.06) : null,
        border: Border.all(
          color: danger
              ? scheme.error.withValues(alpha: 0.45)
              : scheme.outlineVariant,
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
        child: content,
      ),
    );
  }
}

/// Groupes placés côte à côte sur une même rangée (TV : écran sans défilement).
class _SettingsGroupRow extends StatelessWidget {
  const _SettingsGroupRow({required this.groups});

  final List<_SettingsGroup> groups;

  @override
  Widget build(BuildContext context) {
    if (groups.length == 1) return groups.single;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < groups.length; i++) ...[
          if (i > 0) const SizedBox(width: _SettingsSizing.gap),
          Expanded(child: groups[i]),
        ],
      ],
    );
  }
}

class _SettingsGrid extends StatelessWidget {
  const _SettingsGrid({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final gap =
          _SettingsSizingScope.of(context) != null ? _SettingsSizing.gap : 6.0;
      final columns = _SettingsSizingScope.of(context) != null
          ? children.length.clamp(1, 6)
          : ((constraints.maxWidth + gap) / 78)
              .floor()
              .clamp(1, children.length.clamp(1, 6));
      final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
      return Column(
        children: [
          for (var start = 0; start < children.length; start += columns) ...[
            if (start > 0) SizedBox(height: gap),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = start;
                    i < children.length && i < start + columns;
                    i++) ...[
                  if (i > start) SizedBox(width: gap),
                  SizedBox(width: width, child: children[i]),
                ],
              ],
            ),
          ],
        ],
      );
    },);
  }
}

/// ─── Tuile de navigation réutilisable ────────────────────────────
class _NavTile extends ConsumerWidget {
  const _NavTile({
    required this.icon,
    required this.title,
    this.subtitle = '',
    required this.onTap,
    this.iconAsset,
    this.autofocus = false,
    this.danger = false,
  });

  final IconData icon;
  final String? iconAsset;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  /// Focus initial (premier élément de l'écran, en mode TV).
  final bool autofocus;

  /// Action destructive : pastille et libellé teintés en rouge.
  final bool danger;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final accent = danger ? scheme.error : scheme.primary;
    final isTv = ref.watch(realTvProvider);
    final sizing = _SettingsSizingScope.of(context);
    return LayoutBuilder(builder: (context, constraints) {
      final targetSize = sizing?.diameter ??
          (MediaQuery.orientationOf(context) == Orientation.landscape
              ? (MediaQuery.sizeOf(context).height * 0.22).clamp(0.0, 160.0)
              : isTv
                  ? 98.8
                  : 78.0);
      final diameter = (constraints.maxWidth - 6).clamp(0.0, targetSize);
      return TvFocus(
        key: ValueKey('settings-tile-$title'),
        autofocus: autofocus,
        onActivate: onTap,
        enableTvEffects: false,
        child: Builder(
          builder: (context) {
            final focused = Focus.of(context).hasFocus;
            return ExcludeFocus(
              // Un seul anneau de focus : celui de la pastille circulaire.
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: onTap,
                  borderRadius: BorderRadius.circular(16),
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                        horizontal: 3, vertical: sizing == null ? 4 : 2,),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          key: ValueKey('settings-icon-$title'),
                          width: diameter,
                          height: diameter,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: danger
                                ? scheme.error.withValues(alpha: 0.12)
                                : scheme.surfaceContainer,
                            border: Border.all(
                              color:
                                  accent.withValues(alpha: focused ? 1 : 0.5),
                              width: focused ? 3 : 1,
                            ),
                            boxShadow: focused
                                ? [
                                    BoxShadow(
                                      color: accent.withValues(alpha: 0.4),
                                      blurRadius: 14,
                                    ),
                                  ]
                                : null,
                          ),
                          child: Center(
                            child: iconAsset != null
                                ? Image.asset(
                                    iconAsset!,
                                    width: diameter * 0.65,
                                    height: diameter * 0.65,
                                    excludeFromSemantics: true,
                                  )
                                : Stack(
                                    alignment: Alignment.center,
                                    children: [
                                      Icon(icon,
                                          size: diameter * 0.46,
                                          color: accent,),
                                      Positioned(
                                        right: diameter * 0.23,
                                        top: diameter * 0.23,
                                        child: Container(
                                          width: diameter * 0.07,
                                          height: diameter * 0.07,
                                          decoration: const BoxDecoration(
                                            color: Colors.orange,
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                          ),
                        ),
                        SizedBox(height: sizing == null ? 4 : 2),
                        Text(
                          title,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: (sizing?.fontSize ?? 15.6) - 2,
                            fontWeight: FontWeight.w700,
                            color: danger
                                ? scheme.error
                                : focused
                                    ? scheme.primary
                                    : scheme.onSurface,
                          ),
                        ),
                        if (subtitle.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            subtitle,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 11.7,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      );
    },);
  }
}

/// ─── COMPTE ──────────────────────────────────────────────────────
class _AccountSection {
  static List<_SettingsGroup> groups(BuildContext context) {
    final l = AppLocalizations.of(context);
    return [
      _SettingsGroup(title: l.sectionAccountProfile, children: [
        _NavTile(
          // Premier élément focusable de l'écran : focus initial en mode TV.
          autofocus: true,
          icon: Icons.manage_accounts_rounded,
          iconAsset: 'assets/icons/settings-profile.png',
          title: l.accountProfiles,
          onTap: () =>           context.go('/profiles?from=settings'),
        ),
        _NavTile(
          icon: Icons.subscriptions_rounded,
          iconAsset: 'assets/icons/settings-subscription.png',
          title: l.accountSubscriptions,
          onTap: () => context.go('/subscriptions'),
        ),
        _NavTile(
          icon: Icons.settings_outlined,
          iconAsset: 'assets/icons/settings-preferences.png',
          title: l.accountPreferences,
          onTap: () => context.go('/profile/preferences'),
        ),
        _NavTile(
          icon: Icons.workspace_premium_rounded,
          title: l.premiumTitle,
          onTap: () => context.push('/premium'),
        ),
      ],),
    ];
  }

  static Widget deviceProfileTile(BuildContext context) {
    final l = AppLocalizations.of(context);
    return _NavTile(
      icon: Icons.memory_rounded,
      title: l.accountDeviceProfile,
      onTap: () => context.go('/onboarding?from=settings'),
    );
  }

  static Widget cloudBackupTile(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    return _NavTile(
      icon: Icons.cloud_outlined,
      iconAsset: 'assets/icons/settings-backup.png',
      title: l.sectionBackup,
      onTap: () => _showSettingsDialog(
        context,
        title: '${l.settingsCloudAccount} · ${l.sectionBackup}',
        compact: true,
        child: _CloudBackupOptions(screenContext: context, screenRef: ref),
      ),
    );
  }

  static List<Widget> cloudStatus(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final syncState = ref.watch(encryptedActivitySyncProvider);
    return [
      if (syncState.error != null ||
          syncState.realtimeError != null ||
          syncState.conflictScope != null)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Text(
            syncState.conflictScope != null
                ? l.cloudConflictHelp
                : l.cloudOperationFailed,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      if (syncState.unlocked)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
              l.cloudSyncLastSync(_formatTime(syncState.lastSyncAt, l.never)),),
        ),
      if (syncState.unlocked && syncState.busy)
        ListTile(title: Text(l.cloudStartingSync)),
    ];
  }

  static Future<void> _exportSettings(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final l = AppLocalizations.of(context);
    final s = ref.read(advancedSettingsProvider);
    final prefs = ref.read(preferencesProvider);
    final json = await SettingsBackupService().exportToJson(
      advancedSettings: s,
      userPreferences: prefs,
    );
    // L'export est du vrai I/O : l'utilisateur peut quitter les réglages entre
    // l'appel et l'écriture. `context.mounted` ne protégeait que le SnackBar,
    // la ligne suivante lisait `ref` sans garde.
    if (!context.mounted) return;
    await ref.read(storageServiceProvider).setSetting('settings_backup', json);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l.snackBackupExported)),
      );
    }
  }

  static Future<void> _importSettings(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final l = AppLocalizations.of(context);
    final backup =
        ref.read(storageServiceProvider).getSetting('settings_backup');
    if (backup == null || backup.isEmpty) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l.snackNoBackup)),
        );
      }
      return;
    }
    final result = await SettingsBackupService().importFromJson(
      backup,
      ref.read(advancedSettingsProvider.notifier),
      ref.read(preferencesProvider.notifier),
    );
    // L'import réécrit les réglages : l'écran peut avoir été quitté entre-temps.
    if (!context.mounted) return;
    if (result.success) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l.snackImportSuccess)));
    } else {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
            SnackBar(content: Text(l.snackImportError(result.message))),);
    }
  }

  static String _formatTime(DateTime? dt, String neverLabel) {
    if (dt == null) return neverLabel;
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final mo = dt.month.toString().padLeft(2, '0');
    return '$d/$mo/${dt.year} $h:$m';
  }
}

class _CloudBackupOptions extends ConsumerWidget {
  const _CloudBackupOptions({
    required this.screenContext,
    required this.screenRef,
  });

  final BuildContext screenContext;
  final WidgetRef screenRef;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final syncState = ref.watch(encryptedActivitySyncProvider);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SettingsGrid(children: [
          _NavTile(
            autofocus: true,
            icon: Icons.account_circle_outlined,
            title: l.settingsCloudAccount,
            subtitle: l.settingsCloudSignIn,
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                  builder: (_) => const CloudAccountScreen(),),
            ),
          ),
          _NavTile(
            icon: Icons.upload_outlined,
            title: l.backupExport,
            subtitle: l.backupExportSubtitle,
            onTap: () {
              Navigator.of(context).pop();
              unawaited(
                  _AccountSection._exportSettings(screenContext, screenRef),);
            },
          ),
          _NavTile(
            icon: Icons.download_outlined,
            title: l.backupImport,
            subtitle: l.backupImportSubtitle,
            onTap: () {
              Navigator.of(context).pop();
              unawaited(
                  _AccountSection._importSettings(screenContext, screenRef),);
            },
          ),
          if (syncState.unlocked &&
              !syncState.busy &&
              syncState.conflictScope == null)
            _NavTile(
              icon: Icons.sync_rounded,
              title: l.cloudSyncNow,
              subtitle: l.cloudSyncNowSubtitle,
              onTap: () =>
                  ref.read(encryptedActivitySyncProvider.notifier).syncAll(),
            ),
        ],),
        ..._AccountSection.cloudStatus(context, ref),
      ],
    );
  }
}

class _DnsProviderTile extends ConsumerWidget {
  const _DnsProviderTile();

  static const _options = <String>[
    '1.1.1.1 (Cloudflare DoH)',
    '8.8.8.8 (Google DoH)',
    'Automatique (Système)',
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final s = ref.watch(advancedSettingsProvider);
    final n = ref.read(advancedSettingsProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(l.dnsProvider),
        Text(l.dnsProviderSubtitle,
            style: Theme.of(context).textTheme.bodySmall,),
        for (final option in _options)
          _SettingsToggle(
            title: option == _options.last ? l.settingsSystemAutomatic : option,
            value: option ==
                (_options.contains(s.dnsProvider)
                    ? s.dnsProvider
                    : _options.last),
            onChanged: (_) {
              if (s.dnsProvider != option) n.setDnsProvider(option);
            },
            checkbox: true,
          ),
      ],
    );
  }
}

/// ─── LECTURE & AUDIO ─────────────────────────────────────────────
class _PlayerAudioSection {
  static Widget engineTile(BuildContext context) {
    final l = AppLocalizations.of(context);
    return _NavTile(
      icon: Icons.play_circle_outline,
      iconAsset: 'assets/icons/settings-player.png',
      title: l.enginesTile,
      onTap: () => showPlayerEngineConfigSheet(context),
    );
  }

  static Widget combinedTile(BuildContext context) {
    final l = AppLocalizations.of(context);
    return _NavTile(
      icon: Icons.tune_rounded,
      iconAsset: 'assets/icons/settings-accessibility.png',
      title: l.sectionAccessibility,
      onTap: () => showDialog<void>(
        context: context,
        builder: (_) => const _CombinedSettingsDialog(),
      ),
    );
  }

}
