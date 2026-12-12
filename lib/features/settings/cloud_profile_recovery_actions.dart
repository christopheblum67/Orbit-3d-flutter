part of 'cloud_profile_recovery_screen.dart';

// ignore_for_file: invalid_use_of_protected_member

extension _RecoveryActions on _CloudProfileRecoveryScreenState {
  Future<String?> _requestCloudResetCode(String currentCode) async {
    var code = '';
    var confirmation = '';
    String? error;
    return showDialog<String>(
      context: context,
      builder: (dialogContext) => DpadScope(
        child: StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text(AppLocalizations.of(context).cloudResetTitle),
            scrollable: true,
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(AppLocalizations.of(context).cloudResetHelp),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('cloud-reset-code'),
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  onChanged: (value) => code = value,
                  decoration: InputDecoration(
                    labelText: AppLocalizations.of(context).cloudNewCode,
                  ),
                ),
                TextField(
                  key: const ValueKey('cloud-reset-confirmation'),
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  onChanged: (value) => confirmation = value,
                  decoration: InputDecoration(
                    labelText: AppLocalizations.of(context).cloudConfirmCode,
                  ),
                  onSubmitted: (_) {
                    if (!_validResetCode(code, confirmation, currentCode)) {
                      setDialogState(() => error =
                          AppLocalizations.of(context).cloudResetCodeError,);
                    } else {
                      Navigator.pop(dialogContext, code);
                    }
                  },
                ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: Text(AppLocalizations.of(context).cancel),
              ),
              FilledButton(
                onPressed: () {
                  if (!_validResetCode(code, confirmation, currentCode)) {
                    setDialogState(() => error =
                        AppLocalizations.of(context).cloudResetCodeError,);
                  } else {
                    Navigator.pop(dialogContext, code);
                  }
                },
                child: Text(AppLocalizations.of(context).reset),
              ),
            ],
          ),
        ),
      ),
    );
  }

  bool _validResetCode(String code, String confirmation, String currentCode) =>
      RegExp(r'^[0-9]{3,10}$').hasMatch(code) &&
      code != currentCode &&
      confirmation == code;

  Future<void> _resetCloud(String uid) async {
    final l = AppLocalizations.of(context);
    if (ref.read(encryptedActivitySyncProvider).busy) {
      setState(() => _message = l.cloudWaitReset);
      return;
    }
    final newCode = await _requestCloudResetCode(_phrase.text);
    if (newCode == null || !mounted || _auth.currentUser?.uid != uid) return;
    if (ref.read(encryptedActivitySyncProvider).unlocked) {
      ref.read(encryptedActivitySyncProvider.notifier).lock();
    }
    final reset = await _run(() async {
      await _recovery.resetCloud(uid, newCode);
      if (!mounted) return;
      _phrase.text = newCode;
      _legacyPhrase = false;
      _selectedProfiles.clear();
      _catalog = ProfileCatalogSnapshot(
        revision: 0,
        profiles: const {},
        verified: true,
      );
      _loadedUid = uid;
      _message = l.cloudResetComplete;
    });
    if (reset && mounted) setState(() {});
  }

  Future<void> _unlockActivity(
      String uid, ProfileCatalogSnapshot catalog,) async {
    final phrase = _phrase.text;
    final l = AppLocalizations.of(context);
    if (!await _confirm(
      l.cloudSyncProfileTitle,
      l.cloudSyncProfileHelp,
    )) {
      return;
    }
    final initialConflictChoice = await _chooseInitialSource();
    if (initialConflictChoice == null) return;
    if (!mounted) return;
    if (_phrase.text != phrase ||
        _auth.currentUser?.uid != uid ||
        !identical(_catalog, catalog)) {
      setState(() => _message = l.cloudPhraseChanged);
      return;
    }
    await _run(() async {
      await ref.read(encryptedActivitySyncProvider.notifier).unlock(
            auth: _auth,
            uid: uid,
            phrase: phrase,
            catalog: catalog,
            initialConflictChoice: initialConflictChoice,
          );
    });
  }

  Future<void> _syncSelected(
    String uid,
    List<UserProfile> localProfiles, {
    bool confirm = true,
  }) async {
    final l = AppLocalizations.of(context);
    final catalog = _catalog;
    if (catalog == null) return;
    final localSelected = localProfiles
        .where((profile) => _selectedProfiles.contains(profile.id))
        .toList();
    final localIds = localProfiles.map((profile) => profile.id).toSet();
    final cloudOnly = catalog.profiles.entries
        .where((entry) =>
            !localIds.contains(entry.key) &&
            _selectedProfiles.contains(entry.key),)
        .toList();
    if (localSelected.isEmpty && cloudOnly.isEmpty) return;
    final phrase = _phrase.text;
    final selectedProfiles = [
      ...localSelected,
      ...cloudOnly.map((entry) => UserProfile.fromMap(entry.value)),
    ];
    final names =
        selectedProfiles.map((profile) => profile.firstName).join(', ');
    if (confirm && !await _confirmProfiles(selectedProfiles)) return;
    final initialConflictChoice = await _chooseInitialSource();
    if (initialConflictChoice == null) return;
    if (!mounted) return;
    if (_auth.currentUser?.uid != uid ||
        _phrase.text != phrase ||
        !identical(_catalog, catalog)) {
      setState(() => _message = l.cloudAccountChanged);
      return;
    }
    if (confirm && catalog.revision == 0) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (_) => _ConfirmBackupDialog(
          name: names,
          phrase: phrase,
          legacy: _legacyPhrase,
          multiple: true,
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    if (ref.read(encryptedActivitySyncProvider).busy) {
      setState(() => _message = l.cloudWaitSelection);
      return;
    }
    if (ref.read(encryptedActivitySyncProvider).unlocked) {
      ref.read(encryptedActivitySyncProvider.notifier).lock();
    }
    ProfileCatalogSnapshot? updated;
    final saved = await _run(() async {
      if (_auth.currentUser?.uid != uid ||
          _phrase.text != phrase ||
          !identical(_catalog, catalog)) {
        throw StateError(l.cloudAccountChanged);
      }
      final fresh = await ref.refresh(profilesProvider.future);
      if (!mounted) return;
      if (_auth.currentUser?.uid != uid ||
          _phrase.text != phrase ||
          !identical(_catalog, catalog)) {
        throw StateError(l.cloudAccountChanged);
      }
      final freshById = {for (final profile in fresh) profile.id: profile};
      for (final profile in localSelected) {
        if (freshById[profile.id] == null ||
            jsonEncode(freshById[profile.id]!.toMap()) !=
                jsonEncode(profile.toMap())) {
          throw StateError(l.cloudProfilesChanged);
        }
      }
      for (final (index, entry) in cloudOnly.indexed) {
        if (freshById.containsKey(entry.key)) {
          throw StateError(l.cloudProfilesChanged);
        }
        setState(() =>
            _progress = l.cloudRestoringProfiles(index + 1, cloudOnly.length),);
        try {
          await _recovery.restore(uid, phrase, entry.key);
        } finally {
          if (mounted) ref.invalidate(profilesProvider);
        }
        if (!mounted ||
            _auth.currentUser?.uid != uid ||
            _phrase.text != phrase ||
            !identical(_catalog, catalog)) {
          throw StateError(l.cloudAccountChanged);
        }
      }
      final restoredProfiles = await ref.refresh(profilesProvider.future);
      if (!mounted) return;
      if (_auth.currentUser?.uid != uid ||
          _phrase.text != phrase ||
          !identical(_catalog, catalog)) {
        throw StateError(l.cloudAccountChanged);
      }
      final restoredById = {
        for (final profile in restoredProfiles) profile.id: profile,
      };
      final selected = <UserProfile>[...localSelected];
      for (final entry in cloudOnly) {
        final profile = restoredById[entry.key];
        if (profile == null) {
          throw StateError(l.cloudRestoredProfileMissing);
        }
        selected.add(profile);
      }
      void checkProfiles() {
        final box = Hive.box<dynamic>('profiles');
        for (final profile in selected) {
          final value = box.get(profile.id);
          if (value is! Map ||
              jsonEncode(validateCloudProfile(deepRetypeMap(value), profile.id)
                      .toMap(),) !=
                  jsonEncode(profile.toMap())) {
            throw StateError(l.cloudProfilesChanged);
          }
        }
      }

      setState(() => _progress = l.cloudCheckingProfiles);
      updated = await _recovery.publishMissing(
        uid,
        phrase,
        selected,
        checkProfiles: checkProfiles,
      );
      if (!mounted) return;
      if (_auth.currentUser?.uid != uid || _phrase.text != phrase) {
        throw StateError(l.cloudAccountChanged);
      }
      _catalog = updated;
      _loadedUid = uid;
    }, errorPrefix: cloudOnly.isEmpty ? null : l.cloudPartialRestore,);
    if (!saved || !mounted || updated == null) return;
    final syncStarted = await _run(() async {
      setState(() => _progress = l.cloudStartingSync);
      await ref.read(encryptedActivitySyncProvider.notifier).unlock(
            auth: _auth,
            uid: uid,
            phrase: phrase,
            catalog: updated!,
            profileIds: {
              ...localSelected.map((profile) => profile.id),
              ...cloudOnly.map((entry) => entry.key),
            },
            initialConflictChoice: initialConflictChoice,
          );
    }, errorPrefix: l.cloudProfilesBackedUp,);
    final activity = ref.read(encryptedActivitySyncProvider);
    if (confirm &&
        syncStarted &&
        mounted &&
        activity.error == null &&
        activity.lastSyncAt != null) {
      await _showSyncCompletionDialog();
    }
  }

  Future<void> _showSyncCompletionDialog() => showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(AppLocalizations.of(dialogContext).cloudSyncFinished),
          content:
              Text(AppLocalizations.of(dialogContext).cloudSyncFinishedHelp),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(AppLocalizations.of(context).commonOk),
            ),
          ],
        ),
      );

  Future<void> _resolveConflict(ScopeConflictChoice choice) async {
    final cloud = choice == ScopeConflictChoice.cloud;
    final l = AppLocalizations.of(context);
    if (!await _confirm(
      l.cloudResolveTitle,
      cloud ? l.cloudResolveRemoteHelp : l.cloudResolveLocalHelp,
      focusConfirm: true,
    )) {
      return;
    }
    if (!mounted) return;
    _requestSyncCompletionDialog = true;
    await ref
        .read(encryptedActivitySyncProvider.notifier)
        .resolveConflict(choice);
  }

  Future<void> _syncAllManually() async {
    final activity = ref.read(encryptedActivitySyncProvider);
    if (!activity.unlocked || activity.busy) return;
    _requestSyncCompletionDialog = true;
    await ref.read(encryptedActivitySyncProvider.notifier).syncAll();
  }
}
