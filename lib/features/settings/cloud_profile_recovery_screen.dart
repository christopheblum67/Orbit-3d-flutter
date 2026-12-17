import 'dart:async';
import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';
import 'package:orbit_3d_flutter/core/utils/json_retyping.dart';
import 'package:orbit_3d_flutter/core/widgets/dpad_scope.dart';
import 'package:orbit_3d_flutter/core/widgets/profile_avatar.dart';
import 'package:orbit_3d_flutter/models/user_profile.dart';
import 'package:orbit_3d_flutter/features/settings/pairing_scanner_screen.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/services/cloud_sync/cloud_profile_recovery.dart';
import 'package:orbit_3d_flutter/services/cloud_sync/cloud_pairing_service.dart';
import 'package:orbit_3d_flutter/services/cloud_sync/encrypted_activity_sync_provider.dart';
import 'package:orbit_3d_flutter/services/cloud_sync/encrypted_cloud_store.dart';
import 'package:orbit_3d_flutter/services/cloud_sync/encrypted_profile_catalog.dart';
import 'package:orbit_3d_flutter/services/cloud_sync/encrypted_scope_sync.dart';
import 'package:orbit_3d_flutter/services/cloud_sync/encrypted_scope_store.dart';

part 'cloud_profile_recovery_actions.dart';
part 'cloud_profile_recovery_body.dart';

String _scopeLabel(AppLocalizations l, String scope) => switch (scope) {
      'favorites' => l.cloudScopeFavorites,
      'radioFavorites' => l.cloudScopeRadioFavorites,
      'recents' => l.cloudScopeRecents,
      'watched' => l.cloudScopeWatched,
      'playback' => l.cloudScopePlayback,
      'preferences' => l.cloudScopePreferences,
      'profile' => l.cloudScopeProfile,
      'subscriptions' => l.cloudScopeSubscriptions,
      _ => l.cloudScopeData,
    };

class CloudProfileRecoveryScreen extends ConsumerStatefulWidget {
  const CloudProfileRecoveryScreen(
      {super.key,
      this.auth,
      this.recovery,
      this.initialPhrase,
      this.initialProfileIds = const {},});

  final FirebaseAuth? auth;
  final CloudProfileRecovery? recovery;
  final String? initialPhrase;
  final Set<String> initialProfileIds;

  @override
  ConsumerState<CloudProfileRecoveryScreen> createState() =>
      _CloudProfileRecoveryScreenState();
}

class _CloudProfileRecoveryScreenState
    extends ConsumerState<CloudProfileRecoveryScreen> {
  final _phrase = TextEditingController();
  late final FirebaseAuth _auth;
  late final Stream<User?> _authChanges;
  late final CloudProfileRecovery _recovery;
  ProfileCatalogSnapshot? _catalog;
  String? _loadedUid;
  String? _message;
  bool _busy = false;
  String? _progress;
  bool _obscurePhrase = true;
  bool _legacyPhrase = false;
  bool _requestSyncCompletionDialog = false;
  final _selectedProfiles = <String>{};
  late final Set<String> _pendingAutoSyncProfiles;
  String? _activeUid;
  StreamSubscription<User?>? _authSubscription;

  @override
  void initState() {
    super.initState();
    _pendingAutoSyncProfiles = Set.of(widget.initialProfileIds);
    _auth = widget.auth ?? FirebaseAuth.instance;
    if (widget.initialPhrase != null) _phrase.text = widget.initialPhrase!;
    if (widget.initialPhrase?.isNotEmpty == true &&
        !RegExp(r'^[0-9]{3,10}$').hasMatch(widget.initialPhrase!)) {
      _legacyPhrase = true;
    }
    _authChanges = _auth.authStateChanges();
    _activeUid = _auth.currentUser?.uid;
    _authSubscription = _auth.authStateChanges().listen((user) {
      if (user?.uid == _activeUid) return;
      _activeUid = user?.uid;
      if (!mounted) return;
      setState(() {
        _phrase.clear();
        _catalog = null;
        _loadedUid = null;
        _message = null;
        _obscurePhrase = true;
        _legacyPhrase = false;
        _selectedProfiles.clear();
        _pendingAutoSyncProfiles.clear();
      });
    });
    _recovery = widget.recovery ??
        CloudProfileRecovery(
          catalog: EncryptedProfileCatalog(
            EncryptedCloudStore(
                store: FirestoreEncryptedDocumentStore(auth: _auth),),
          ),
          profileScopes: EncryptedScopeStore(
            EncryptedCloudStore(
                store: FirestoreEncryptedDocumentStore(auth: _auth),),
          ),
          currentUid: () {
            final user = _auth.currentUser;
            return user == null || user.isAnonymous ? null : user.uid;
          },
          addLocalProfile: addRecoveredLocalProfile,
          forgetSyncState: HiveScopeBaselineStore().deleteForProfile,
        );
    final user = _auth.currentUser;
    if (widget.initialPhrase?.isNotEmpty == true &&
        user != null &&
        !user.isAnonymous) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            _auth.currentUser?.uid == user.uid &&
            _phrase.text == widget.initialPhrase &&
            !_busy) {
          unawaited(_load(user.uid));
        }
      });
    }
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    _phrase.dispose();
    super.dispose();
  }

  Future<bool> _run(
    Future<void> Function() action, {
    String? errorPrefix,
  }) async {
    final l = AppLocalizations.of(context);
    setState(() {
      _busy = true;
      _message = null;
      _progress = null;
    });
    var succeeded = false;
    try {
      await action();
      succeeded = true;
    } on CloudSyncConflict {
      _message = l.cloudChangedElsewhere;
      _catalog = null;
    } on SecretBoxAuthenticationError {
      _message = _legacyPhrase ? l.cloudBadPhrase : l.cloudBadCode;
      _catalog = null;
    } on FirebaseException {
      _message = l.cloudAccessFailed;
    } on FormatException {
      _message = l.cloudInvalidData;
    } on StateError catch (error) {
      _message = error.message.toString();
    } catch (_) {
      _message = l.cloudOperationFailed;
    } finally {
      if (!succeeded && errorPrefix != null && _message != null) {
        _message = '$errorPrefix $_message';
      }
      if (mounted) {
        setState(() {
          _busy = false;
          _progress = null;
        });
      }
    }
    return succeeded;
  }

  Future<bool> _confirm(String title, String detail,
          {bool focusConfirm = false,}) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => DpadScope(
          child: AlertDialog(
            title: Text(title),
            scrollable: true,
            content: Text(detail),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(AppLocalizations.of(context).cancel),
              ),
              FilledButton(
                autofocus: focusConfirm,
                onPressed: () => Navigator.pop(context, true),
                child: Text(AppLocalizations.of(context).cloudConfirm),
              ),
            ],
          ),
        ),
      ) ??
      false;

  Future<bool> _confirmProfiles(List<UserProfile> profiles) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => DpadScope(
          child: AlertDialog(
            title: Text(AppLocalizations.of(context).cloudShareProfilesTitle),
            scrollable: true,
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final profile in profiles)
                  ListTile(
                    leading: ProfileAvatar(profile: profile, size: 40),
                    title: Text(profile.firstName),
                    subtitle: profiles
                                .where((other) =>
                                    other.firstName.trim().toLowerCase() ==
                                    profile.firstName.trim().toLowerCase(),)
                                .length >
                            1
                        ? Text(AppLocalizations.of(context)
                            .cloudDuplicateProfileId(profile.id),)
                        : null,
                  ),
                Text(AppLocalizations.of(context).cloudShareProfilesHelp),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(AppLocalizations.of(context).cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(AppLocalizations.of(context).cloudConfirm),
              ),
            ],
          ),
        ),
      ) ??
      false;

  Future<ScopeConflictChoice?> _chooseInitialSource() =>
      showDialog<ScopeConflictChoice>(
        context: context,
        builder: (context) => DpadScope(
          child: AlertDialog(
            title: Text(AppLocalizations.of(context).cloudChooseSourceTitle),
            scrollable: true,
            content: Text(AppLocalizations.of(context).cloudChooseSourceHelp),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(AppLocalizations.of(context).cancel),
              ),
              OutlinedButton(
                onPressed: () =>
                    Navigator.pop(context, ScopeConflictChoice.local),
                child: Text(AppLocalizations.of(context).cloudSourceLocal),
              ),
              FilledButton(
                onPressed: () =>
                    Navigator.pop(context, ScopeConflictChoice.cloud),
                child: Text(AppLocalizations.of(context).cloudSourceRemote),
              ),
            ],
          ),
        ),
      );

  Future<void> _load(String uid, {bool afterPublish = false}) async {
    final l = AppLocalizations.of(context);
    ProfileCatalogSnapshot? loaded;
    final success = await _run(() async {
      if (_phrase.text.isEmpty) {
        throw StateError(l.cloudAskAdult);
      }
      if (!_legacyPhrase && !RegExp(r'^[0-9]{3,10}$').hasMatch(_phrase.text)) {
        throw StateError(l.cloudCodeLength);
      }
      final phrase = _phrase.text;
      final snapshot = await _recovery.load(uid, phrase);
      loaded = snapshot;
      if (!mounted) return;
      if (_auth.currentUser?.uid != uid || _phrase.text != phrase) {
        throw StateError(l.cloudAccountChanged);
      }
      _catalog = snapshot;
      _loadedUid = uid;
      _message = afterPublish
          ? l.cloudBackupRefreshed
          : snapshot.revision == 0
              ? snapshot.verified
                  ? l.cloudAccessEmpty
                  : l.cloudCodeUnverified
              : snapshot.profiles.isEmpty
                  ? l.cloudAccessEmpty
                  : l.cloudAccessChoose;
    }, errorPrefix: afterPublish ? l.cloudBackupRefreshFailed : null,);
    if (!success ||
        !mounted ||
        afterPublish ||
        _pendingAutoSyncProfiles.isEmpty) {
      return;
    }
    final snapshot = loaded!;
    final requested = Set<String>.of(_pendingAutoSyncProfiles);
    _pendingAutoSyncProfiles.clear();
    final missing = requested.difference(snapshot.profiles.keys.toSet());
    if (missing.isNotEmpty) {
      setState(() => _message = l.cloudPhoneProfilesMissing);
      return;
    }
    List<UserProfile>? localProfiles;
    final localLoadSucceeded = await _run(() async {
      localProfiles = await ref.read(profilesProvider.future);
    });
    if (!localLoadSucceeded || !mounted || localProfiles == null) return;
    setState(() {
      _selectedProfiles
        ..clear()
        ..addAll(requested);
      _message = l.cloudPhoneProfilesReceived;
    });
    await _syncSelected(uid, localProfiles!, confirm: false);
  }

  Future<void> _publish(String uid, UserProfile profile) async {
    final l = AppLocalizations.of(context);
    final phrase = _phrase.text;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (_) => _ConfirmBackupDialog(
          name: profile.firstName, phrase: phrase, legacy: _legacyPhrase,),
    );
    if (accepted != true) return;
    if (!mounted) return;
    if (_phrase.text != phrase || _auth.currentUser?.uid != uid) {
      setState(() => _message = l.cloudPhraseChanged);
      return;
    }
    final saved = await _run(() async {
      await _recovery.publish(uid, phrase, profile);
      if (!mounted) return;
      _catalog = null;
      _loadedUid = null;
    });
    if (saved &&
        mounted &&
        _auth.currentUser?.uid == uid &&
        _phrase.text == phrase) {
      await _load(uid, afterPublish: true);
    }
  }

  Future<void> _restore(String uid, String id, String name) async {
    final l = AppLocalizations.of(context);
    if (!await _confirm(
      l.cloudRestoreTitle,
      l.cloudRestoreHelp(name),
    )) {
      return;
    }
    if (!mounted) return;
    await _run(() async {
      await _recovery.restore(uid, _phrase.text, id);
      if (!mounted) return;
      ref.invalidate(profilesProvider);
      _message = l.cloudProfileRestored;
    });
  }

  Future<void> _deleteCloudProfile(String uid, String id, String name) async {
    final l = AppLocalizations.of(context);
    if (!await _confirm(
      l.cloudDeleteTitle(name),
      l.cloudDeleteHelp,
    )) {
      return;
    }
    if (!mounted || _auth.currentUser?.uid != uid) return;
    final activity = ref.read(encryptedActivitySyncProvider);
    if (activity.busy) {
      setState(() => _message = l.cloudWaitDelete);
      return;
    }
    if (activity.unlocked) {
      ref.read(encryptedActivitySyncProvider.notifier).lock();
    }
    final phrase = _phrase.text;
    final removed = await _run(() async {
      await _recovery.deleteCloudProfile(uid, phrase, id);
      if (!mounted) return;
      _selectedProfiles.remove(id);
      _catalog = null;
      _loadedUid = null;
    });
    if (removed && mounted && _auth.currentUser?.uid == uid) {
      await _load(uid);
    }
  }


  @override
  Widget build(BuildContext context) {
    ref.listen(encryptedActivitySyncProvider, (previous, next) {
      if (previous?.busy != true || next.busy) {
        return;
      }
      if (next.error != null) {
        _requestSyncCompletionDialog = false;
        return;
      }
      if (next.lastSyncAt == null || _catalog == null) return;
      final showCompletionDialog = _requestSyncCompletionDialog;
      _requestSyncCompletionDialog = false;
      final uid = _loadedUid;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            uid == null ||
            _busy ||
            ref.read(encryptedActivitySyncProvider).busy ||
            _auth.currentUser?.uid != uid ||
            _catalog == null ||
            ModalRoute.of(context)?.isCurrent != true) {
          return;
        }
        unawaited(() async {
          if (showCompletionDialog) {
            await _showSyncCompletionDialog();
          }
          if (mounted) await _load(uid);
        }());
      });
    });
    final activity = ref.watch(encryptedActivitySyncProvider);
    final l = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l.cloudProfilesTitle)),
      body: StreamBuilder<User?>(
        stream: _authChanges,
        builder: (context, auth) {
          final user = auth.data;
          if (user == null || user.isAnonymous) {
            return Padding(
              padding: const EdgeInsets.all(20),
              child: Text(l.cloudSignInToContinue),
            );
          }

          return _buildSignedIn(context, l, user, activity);
        },
      ),
    );
  }
}

class _ConfirmBackupDialog extends StatefulWidget {
  const _ConfirmBackupDialog(
      {required this.name,
      required this.phrase,
      required this.legacy,
      this.multiple = false,});
  final String name;
  final String phrase;
  final bool legacy;
  final bool multiple;

  @override
  State<_ConfirmBackupDialog> createState() => _ConfirmBackupDialogState();
}

class _ConfirmBackupDialogState extends State<_ConfirmBackupDialog> {
  final _confirmation = TextEditingController();
  bool _mismatch = false;
  bool _obscurePhrase = true;

  @override
  void dispose() {
    _confirmation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => DpadScope(
        child: AlertDialog(
          title: Text(widget.multiple
              ? AppLocalizations.of(context).cloudConfirmYourCode
              : AppLocalizations.of(context).cloudBackupTitle,),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                widget.multiple
                    ? AppLocalizations.of(context)
                        .cloudConfirmProfilesHelp(widget.name)
                    : AppLocalizations.of(context).cloudBackupHelp(widget.name),
              ),
              TextField(
                controller: _confirmation,
                obscureText: _obscurePhrase,
                enableSuggestions: false,
                autocorrect: false,
                keyboardType:
                    widget.legacy ? TextInputType.text : TextInputType.number,
                inputFormatters: widget.legacy
                    ? null
                    : [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  labelText: widget.legacy
                      ? AppLocalizations.of(context).cloudConfirmPhrase
                      : AppLocalizations.of(context).cloudConfirmCloudCode,
                  suffixIcon: IconButton(
                    tooltip: _obscurePhrase
                        ? AppLocalizations.of(context).cloudShowConfirmation
                        : AppLocalizations.of(context).cloudHideConfirmation,
                    icon: Icon(_obscurePhrase
                        ? Icons.visibility_off
                        : Icons.visibility,),
                    onPressed: () =>
                        setState(() => _obscurePhrase = !_obscurePhrase),
                  ),
                  errorText: _mismatch
                      ? AppLocalizations.of(context).cloudSecretsMismatch
                      : null,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(AppLocalizations.of(context).cancel),
            ),
            FilledButton(
              onPressed: () {
                if (widget.phrase.isEmpty ||
                    _confirmation.text != widget.phrase) {
                  setState(() => _mismatch = true);
                  return;
                }
                Navigator.pop(context, true);
              },
              child: Text(AppLocalizations.of(context).cloudConfirm),
            ),
          ],
        ),
      );
}
