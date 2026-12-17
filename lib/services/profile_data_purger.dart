import 'package:firebase_auth/firebase_auth.dart';
import 'package:orbit_3d_flutter/core/utils/logger_service.dart';
import 'package:orbit_3d_flutter/services/cloud_sync/cloud_sync_mirror_store.dart';
import 'package:orbit_3d_flutter/services/cloud_sync/encrypted_scope_sync.dart';
import 'package:orbit_3d_flutter/services/favorites_service.dart';
import 'package:orbit_3d_flutter/services/matchmaking_storage_keys.dart';
import 'package:orbit_3d_flutter/services/playback_progress_service.dart';
import 'package:orbit_3d_flutter/services/profile_pin_guard.dart';
import 'package:orbit_3d_flutter/services/radio_favorites_store.dart';
import 'package:orbit_3d_flutter/services/recently_watched_service.dart';
import 'package:orbit_3d_flutter/services/storage_service.dart';
import 'package:orbit_3d_flutter/services/watched_episodes_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Efface les données locales rattachées à un profil supprimé (favoris,
/// historique, reprises, épisodes vus, miroirs et références de synchronisation,
/// recommandations, verrou PIN...).
///
/// La copie cloud n'est jamais touchée : un profil supprimé reste restaurable
/// depuis la récupération cloud. Chaque étape est indépendante : l'échec de
/// l'une n'empêche pas les autres.
class ProfileDataPurger {
  ProfileDataPurger({
    required FavoritesService favorites,
    required RecentlyWatchedService recents,
    required WatchedEpisodesService watched,
    required PlaybackProgressService playback,
    required CloudSyncMirrorStore mirrors,
    required StorageService storage,
    required ProfilePinGuard pinGuard,
    HiveScopeBaselineStore? baselines,
    String? Function()? currentUid,
  })  : _favorites = favorites,
        _recents = recents,
        _watched = watched,
        _playback = playback,
        _mirrors = mirrors,
        _storage = storage,
        _pinGuard = pinGuard,
        _baselines = baselines ?? HiveScopeBaselineStore(),
        _currentUid = currentUid ?? _firebaseUid;

  final FavoritesService _favorites;
  final RecentlyWatchedService _recents;
  final WatchedEpisodesService _watched;
  final PlaybackProgressService _playback;
  final CloudSyncMirrorStore _mirrors;
  final StorageService _storage;
  final ProfilePinGuard _pinGuard;
  final HiveScopeBaselineStore _baselines;
  final String? Function() _currentUid;

  static String? _firebaseUid() {
    try {
      return FirebaseAuth.instance.currentUser?.uid;
    } catch (_) {
      return null;
    }
  }

  /// Retourne les étapes qui ont échoué (liste vide si tout est nettoyé).
  Future<List<String>> purge(String profileId) async {
    if (profileId.isEmpty || profileId.contains(':')) {
      return const ['invalid-profile-id'];
    }
    final failed = <String>[];
    Future<void> step(String name, Future<void> Function() action) async {
      try {
        await action();
      } catch (error) {
        failed.add(name);
        LoggerService.instance.warning(
          'Profile data purge step failed: $name',
          tag: 'ProfileDataPurger',
          error: error,
        );
      }
    }

    await step('favorites', () => _favorites.deleteForProfile(profileId));
    await step('recents', () => _recents.deleteForProfile(profileId));
    await step('watched', () => _watched.deleteForProfile(profileId));
    await step('playback', () => _playback.deleteForProfile(profileId));
    await step('mirrors', () => _mirrors.deleteForProfile(profileId));
    await step('baselines', () async {
      final uid = _currentUid();
      if (uid != null && uid.isNotEmpty) {
        await _baselines.deleteForProfile(uid, profileId);
      }
    });
    await step('recommendations', () async {
      for (final flag in const [kDismissedRecosFlag, kSeenRecosFlag]) {
        await _storage.removeSetting(recoFlagSettingKey(flag, profileId));
      }
      final prefs = await SharedPreferences.getInstance();
      for (final kind in kMatchmakingSnapshotKinds) {
        await prefs.remove(matchmakingSnapshotPrefsKey(profileId, kind));
      }
    });
    await step(
      'radio-favorites',
      () => RadioFavoritesStore.deleteForProfile(profileId),
    );
    await step('pin-attempts', () => _pinGuard.forget(profileId));
    return failed;
  }
}
