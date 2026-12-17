import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:orbit_3d_flutter/providers/core_providers.dart';
import 'package:orbit_3d_flutter/services/cloud_sync/cloud_sync_provider.dart';
import 'package:orbit_3d_flutter/services/profile_data_purger.dart';
import 'package:orbit_3d_flutter/services/profile_pin_guard.dart';

final profileDataPurgerProvider = Provider<ProfileDataPurger>(
  (ref) => ProfileDataPurger(
    favorites: ref.read(favoritesServiceProvider),
    recents: ref.read(recentlyWatchedServiceProvider),
    watched: ref.read(watchedEpisodesServiceProvider),
    playback: ref.read(playbackProgressServiceProvider),
    mirrors: ref.read(cloudSyncMirrorStoreProvider),
    storage: ref.read(storageServiceProvider),
    pinGuard: ref.read(profilePinGuardProvider),
  ),
);
