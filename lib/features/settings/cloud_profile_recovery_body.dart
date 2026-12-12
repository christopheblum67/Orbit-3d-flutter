part of 'cloud_profile_recovery_screen.dart';

// ignore_for_file: invalid_use_of_protected_member

extension _RecoveryBody on _CloudProfileRecoveryScreenState {
  Widget _buildSignedIn(
    BuildContext context,
    AppLocalizations l,
    User user,
    EncryptedActivitySyncState activity,
  ) {
          final local = ref.watch(profilesProvider);
          final catalog = _loadedUid == user.uid ? _catalog : null;
          final activeProfile = ref.watch(currentProfileProvider);
          final activePublished = activeProfile != null &&
              (catalog?.profiles.containsKey(activeProfile.id) ?? false);
          return DpadScope(
              child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        catalog == null
                            ? Icons.cloud_outlined
                            : Icons.people_alt_outlined,
                        color: Theme.of(context).colorScheme.primary,
                        size: 28,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          catalog == null
                              ? l.cloudPrepareCodeHelp
                              : l.cloudChooseProfilesHelp,
                          style: Theme.of(context).textTheme.bodyLarge,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                color: Theme.of(context).colorScheme.surfaceContainerLow,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.hourglass_top_rounded),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(l.cloudFirstSyncHelp),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _phrase,
                obscureText: _obscurePhrase,
                enableSuggestions: false,
                autocorrect: false,
                enabled: !_busy,
                keyboardType:
                    _legacyPhrase ? TextInputType.text : TextInputType.number,
                inputFormatters: _legacyPhrase
                    ? null
                    : [FilteringTextInputFormatter.digitsOnly],
                textInputAction: TextInputAction.done,
                onSubmitted: (_) {
                  if (!_busy) unawaited(_load(user.uid));
                },
                onChanged: (_) {
                  if (activity.unlocked) {
                    ref.read(encryptedActivitySyncProvider.notifier).lock();
                  }
                  setState(() {
                    _catalog = null;
                    _loadedUid = null;
                    _message = null;
                    _selectedProfiles.clear();
                    _pendingAutoSyncProfiles.clear();
                  });
                },
                decoration: InputDecoration(
                  labelText:
                      _legacyPhrase ? l.cloudLegacyPhrase : l.cloudAdultCode,
                  helperText: _legacyPhrase
                      ? l.cloudSamePhraseHelp
                      : l.cloudSameCodeHelp,
                  helperMaxLines: 2,
                  suffixIcon: IconButton(
                    tooltip: _legacyPhrase
                        ? (_obscurePhrase
                            ? l.cloudShowPhrase
                            : l.cloudHidePhrase)
                        : (_obscurePhrase ? l.cloudShowCode : l.cloudHideCode),
                    icon: Icon(_obscurePhrase
                        ? Icons.visibility_off
                        : Icons.visibility,),
                    onPressed: () =>
                        setState(() => _obscurePhrase = !_obscurePhrase),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _busy ? null : () => _load(user.uid),
                child: Text(
                    catalog == null ? l.cloudSeeProfiles : l.cloudRefreshList,),
              ),
              ExpansionTile(
                title: Text(l.cloudAdultOptions),
                children: [
                  SwitchListTile(
                    title: Text(l.cloudUseLegacyPhrase),
                    value: _legacyPhrase,
                    onChanged: _busy
                        ? null
                        : (value) {
                            if (activity.unlocked) {
                              ref
                                  .read(encryptedActivitySyncProvider.notifier)
                                  .lock();
                            }
                            setState(() {
                              _legacyPhrase = value;
                              _phrase.clear();
                              _catalog = null;
                              _loadedUid = null;
                              _message = null;
                              _selectedProfiles.clear();
                              _pendingAutoSyncProfiles.clear();
                            });
                          },
                  ),
                  if (qrPairingAvailable)
                    OutlinedButton(
                      onPressed: _busy ||
                              _phrase.text.isEmpty ||
                              catalog == null
                          ? null
                          : () {
                              final selected = Set<String>.of(
                                _selectedProfiles,
                              );
                              if (selected.any(
                                  (id) => !catalog.profiles.containsKey(id),)) {
                                setState(
                                    () => _message = l.cloudShareBeforePairing,);
                                return;
                              }
                              Navigator.of(context)
                                  .push(MaterialPageRoute<void>(
                                builder: (_) => PairingScannerScreen(
                                  phrase: _phrase.text,
                                  uid: user.uid,
                                  profileIds: selected,
                                  profileNames: selected
                                      .map((id) => catalog
                                          .profiles[id]!['firstName'] as String,)
                                      .toList(),
                                ),
                              ),);
                            },
                      child: Text(l.cloudPairTv),
                    ),
                  if (catalog != null)
                    TextButton(
                      onPressed: _busy ? null : () => _resetCloud(user.uid),
                      child: Text(l.cloudResetAction),
                    ),
                ],
              ),
              if (_busy && !activity.busy) const LinearProgressIndicator(),
              if (_progress != null && !activity.busy) Text(_progress!),
              if (_message != null)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(_message!),
                  ),
                ),
              if (activity.unlocked ||
                  activity.busy ||
                  activity.error != null) ...[
                const SizedBox(height: 12),
                if (activity.realtimeError != null)
                  Text(activity.realtimeError!),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              activity.busy
                                  ? Icons.sync_rounded
                                  : activity.conflictScope != null
                                      ? Icons.warning_amber_rounded
                                      : Icons.cloud_done_rounded,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                activity.busy
                                    ? l.cloudUpdating
                                    : activity.conflictScope != null
                                        ? l.cloudAdultMustChoose
                                        : activity.error ??
                                            l.cloudSharingEnabled,
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
                          ],
                        ),
                        if (activity.busy) ...[
                          const SizedBox(height: 12),
                          LinearProgressIndicator(
                            value: activity.totalScopes == 0
                                ? null
                                : activity.completedScopes /
                                    activity.totalScopes,
                          ),
                          if (activity.totalScopes > 0)
                            Text(
                              l.cloudProgressPercent(
                                (100 *
                                        activity.completedScopes /
                                        activity.totalScopes)
                                    .floor(),
                              ),
                            ),
                          const SizedBox(height: 8),
                          Text(l.cloudKeepOpen),
                        ] else if (activity.error == null &&
                            activity.lastSyncAt != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(l.cloudAutoSharing),
                          ),
                        if (activity.busy && activity.currentScope != null)
                          Text(activity.currentProfileId == null
                              ? l.cloudProgressScope(
                                  _scopeLabel(l, activity.currentScope!),)
                              : l.cloudProgressProfile(
                                  _scopeLabel(l, activity.currentScope!),
                                  catalog?.profiles[activity.currentProfileId]
                                          ?['firstName'] as String? ??
                                      l.cloudProfileFallback,
                                ),),
                      ],
                    ),
                  ),
                ),
                if (activity.conflictScope != null) ...[
                  Text(l.cloudConflictHelp),
                  if (activity.conflictProfileId != null)
                    Text(l.cloudConflictProfile(
                      catalog?.profiles[activity.conflictProfileId]
                              ?['firstName'] as String? ??
                          activity.conflictProfileId!,
                      activity.conflictProfileId!,
                    ),),
                  Text(l.cloudConflictData(
                      _scopeLabel(l, activity.conflictScope!),),),
                  Wrap(
                    spacing: 8,
                    children: [
                      TextButton(
                        onPressed: () =>
                            _resolveConflict(ScopeConflictChoice.local),
                        child: Text(l.cloudKeepLocal),
                      ),
                      TextButton(
                        onPressed: () =>
                            _resolveConflict(ScopeConflictChoice.cloud),
                        child: Text(l.cloudKeepRemote),
                      ),
                    ],
                  ),
                ],
                ExpansionTile(
                  title: Text(l.cloudShareSettings),
                  children: [
                    TextButton(
                      onPressed: activity.busy ? null : _syncAllManually,
                      child: Text(l.cloudUpdateNow),
                    ),
                    TextButton(
                      onPressed: () => ref
                          .read(encryptedActivitySyncProvider.notifier)
                          .lock(),
                      child: Text(l.cloudPause),
                    ),
                  ],
                ),
              ],
              if (catalog != null) ...[
                const SizedBox(height: 16),
                Text(
                  activity.unlocked
                      ? l.cloudSelectProfiles
                      : l.cloudWhichProfiles,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                local.when(
                  loading: () => const CircularProgressIndicator(),
                  error: (_, __) => Text(l.cloudLocalProfilesUnavailable),
                  data: (profiles) {
                    final allIds = {
                      ...profiles.map((profile) => profile.id),
                      ...catalog.profiles.keys,
                    };
                    final allProfiles = {
                      for (final entry in catalog.profiles.entries)
                        entry.key: UserProfile.fromMap(entry.value),
                      for (final profile in profiles) profile.id: profile,
                    };
                    bool hasSameName(UserProfile profile) =>
                        allProfiles.values
                            .where((other) =>
                                other.firstName.trim().toLowerCase() ==
                                profile.firstName.trim().toLowerCase(),)
                            .length >
                        1;
                    return Column(
                      children: [
                        if (allIds.isNotEmpty)
                          TextButton(
                            onPressed: _busy || activity.busy
                                ? null
                                : () => setState(() {
                                      if (allIds
                                          .every(_selectedProfiles.contains)) {
                                        _selectedProfiles.clear();
                                      } else {
                                        _selectedProfiles
                                          ..clear()
                                          ..addAll(allIds);
                                      }
                                    }),
                            child: Text(allIds.every(_selectedProfiles.contains)
                                ? l.cloudUnselectAll
                                : l.cloudSelectAll,),
                          ),
                        if (allIds.isNotEmpty)
                          FilledButton(
                            onPressed: _busy || activity.busy
                                ? null
                                : () {
                                    if (!allIds
                                        .any(_selectedProfiles.contains)) {
                                      setState(() =>
                                          _selectedProfiles.addAll(allIds),);
                                    }
                                    unawaited(
                                        _syncSelected(user.uid, profiles),);
                                  },
                            child: Text(allIds.any(_selectedProfiles.contains)
                                ? l.cloudShareSelected
                                : l.cloudShareAll,),
                          ),
                        ...profiles.map((profile) => Card(
                              margin: const EdgeInsets.symmetric(vertical: 4),
                              child: ListTile(
                                key: ValueKey('profile-tile-${profile.id}'),
                                onTap: _busy || activity.busy
                                    ? null
                                    : () => setState(() {
                                          if (!_selectedProfiles
                                              .remove(profile.id)) {
                                            _selectedProfiles.add(profile.id);
                                          }
                                        }),
                                leading: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Checkbox(
                                      key: ValueKey(
                                          'local-profile-${profile.id}',),
                                      value: _selectedProfiles
                                          .contains(profile.id),
                                      onChanged: _busy || activity.busy
                                          ? null
                                          : (selected) => setState(() {
                                                if (selected == true) {
                                                  _selectedProfiles
                                                      .add(profile.id);
                                                } else {
                                                  _selectedProfiles
                                                      .remove(profile.id);
                                                }
                                              }),
                                    ),
                                    ProfileAvatar(profile: profile, size: 48),
                                  ],
                                ),
                                title: Text(profile.firstName),
                                subtitle: hasSameName(profile)
                                    ? Text(AppLocalizations.of(context)
                                        .cloudDuplicateProfileId(profile.id),)
                                    : null,
                              ),
                            ),),
                        if (catalog.profiles.keys
                            .any((id) => !profiles.any((p) => p.id == id))) ...[
                          const SizedBox(height: 16),
                          Text(l.cloudProfilesToAdd),
                        ],
                        for (final entry in catalog.profiles.entries)
                          if (!profiles.any((p) => p.id == entry.key))
                            Card(
                              margin: const EdgeInsets.symmetric(vertical: 4),
                              child: ListTile(
                                key: ValueKey('profile-tile-${entry.key}'),
                                onTap: _busy || activity.busy
                                    ? null
                                    : () => setState(() {
                                          if (!_selectedProfiles
                                              .remove(entry.key)) {
                                            _selectedProfiles.add(entry.key);
                                          }
                                        }),
                                leading: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Checkbox(
                                      key: ValueKey(
                                          'cloud-profile-${entry.key}',),
                                      value:
                                          _selectedProfiles.contains(entry.key),
                                      onChanged: _busy || activity.busy
                                          ? null
                                          : (selected) => setState(() {
                                                if (selected == true) {
                                                  _selectedProfiles
                                                      .add(entry.key);
                                                } else {
                                                  _selectedProfiles
                                                      .remove(entry.key);
                                                }
                                              }),
                                    ),
                                    ProfileAvatar(
                                        profile: allProfiles[entry.key]!,
                                        size: 48,),
                                  ],
                                ),
                                title: Text(entry.value['firstName'] as String),
                                subtitle: hasSameName(allProfiles[entry.key]!)
                                    ? Text(AppLocalizations.of(context)
                                        .cloudDuplicateProfileId(entry.key),)
                                    : null,
                              ),
                            ),
                        ExpansionTile(
                          title: Text(l.cloudOtherOptions),
                          children: [
                            if (!activity.unlocked)
                              TextButton(
                                onPressed: _busy || !activePublished
                                    ? null
                                    : () => _unlockActivity(user.uid, catalog),
                                child: Text(l.cloudShareActiveOnly),
                              ),
                            for (final profile in profiles)
                              if (!catalog.profiles.containsKey(profile.id))
                                ListTile(
                                  title: Text(profile.firstName),
                                  trailing: TextButton(
                                    onPressed: _busy
                                        ? null
                                        : () => _publish(user.uid, profile),
                                    child: Text(l.cloudBackupAction),
                                  ),
                                ),
                            for (final entry in catalog.profiles.entries)
                              ListTile(
                                title: Text(entry.value['firstName'] as String),
                                subtitle: profiles.any((p) => p.id == entry.key)
                                    ? Text(l.cloudLocalProfileKept)
                                    : null,
                                trailing: Wrap(
                                  spacing: 8,
                                  children: [
                                    if (!profiles.any((p) => p.id == entry.key))
                                      TextButton(
                                        onPressed: _busy
                                            ? null
                                            : () => _restore(
                                                  user.uid,
                                                  entry.key,
                                                  entry.value['firstName']
                                                      as String,
                                                ),
                                        child: Text(l.cloudRecover),
                                      ),
                                    TextButton(
                                      onPressed: _busy || activity.busy
                                          ? null
                                          : () => _deleteCloudProfile(
                                                user.uid,
                                                entry.key,
                                                entry.value['firstName']
                                                    as String,
                                              ),
                                      child: Text(l.cloudDeleteAction),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ],
                    );
                  },
                ),
              ],
            ],
          ),);
  }
}
