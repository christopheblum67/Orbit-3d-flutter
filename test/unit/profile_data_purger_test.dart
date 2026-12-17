import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:orbit_3d_flutter/services/cloud_sync/cloud_sync_mirror_store.dart';
import 'package:orbit_3d_flutter/services/cloud_sync/encrypted_scope_sync.dart';
import 'package:orbit_3d_flutter/services/favorites_service.dart';
import 'package:orbit_3d_flutter/services/matchmaking_storage_keys.dart';
import 'package:orbit_3d_flutter/services/playback_progress_service.dart';
import 'package:orbit_3d_flutter/services/profile_data_purger.dart';
import 'package:orbit_3d_flutter/services/profile_pin_guard.dart';
import 'package:orbit_3d_flutter/services/recently_watched_service.dart';
import 'package:orbit_3d_flutter/services/secret_store.dart';
import 'package:orbit_3d_flutter/services/storage_service.dart';
import 'package:orbit_3d_flutter/services/watched_episodes_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory dir;
  late HiveScopeBaselineStore baselines;
  late ProfileDataPurger purger;
  var uid = 'user-1';

  Future<void> seed(String id) async {
    await Hive.box('favorites').put('$id:movie:1', '{}');
    await Hive.box('favorites').put('$id:subscription:s:movie:2', '{}');
    await Hive.box('recently_watched').put('$id:movie:1', '{}');
    await Hive.box('watched_episodes').put('$id:7:S1E1', '{}');
    await Hive.box('playback_progress').put('profile:$id:m1', '{}');
    await Hive.box('cloud_sync_mirrors').put('favorites:$id', '{}');
    await Hive.box('cloud_sync_mirrors').put('playback:$id', '{}');
    await Hive.box('settings').put(recoFlagSettingKey(kSeenRecosFlag, id), []);
    await Hive.box('settings')
        .put(recoFlagSettingKey(kDismissedRecosFlag, id), []);
    await baselines.write('user-1', id, 'favorites', {'a': 'b'});
    await baselines.write('user-1', id, 'profile', {'a': 'b'});
  }

  Future<List<String>> remaining(String id) async => [
        for (final box in [
          'favorites',
          'recently_watched',
          'watched_episodes',
          'playback_progress',
          'cloud_sync_mirrors',
          'settings',
        ])
          for (final key in Hive.box(box).keys)
            if ('$key'.contains('$id:') ||
                '$key'.endsWith(':$id') ||
                '$key'.endsWith('_$id'))
              '$box/$key',
      ];

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('orbit_purge_');
    Hive.init(dir.path);
    for (final box in [
      'favorites',
      'recently_watched',
      'watched_episodes',
      'playback_progress',
      'cloud_sync_mirrors',
      'settings',
    ]) {
      await Hive.openBox(box);
    }
    overrideSecretStoreForTesting(InMemorySecretStore());
    baselines = HiveScopeBaselineStore();
    uid = 'user-1';
    purger = ProfileDataPurger(
      favorites: FavoritesService(),
      recents: RecentlyWatchedService(),
      watched: WatchedEpisodesService(),
      playback: PlaybackProgressService(),
      mirrors: CloudSyncMirrorStore(),
      storage: StorageService(),
      pinGuard: ProfilePinGuard(),
      baselines: baselines,
      currentUid: () => uid,
    );
    SharedPreferences.setMockInitialValues({
      'radio_favorites_p1': '["r"]',
      'radio_favorites_p10': '["r"]',
      'profile_pin_attempts_p1': '{"failures":1}',
      'profile_pin_attempts_p10': '{"failures":1}',
      matchmakingSnapshotPrefsKey('p1', 'movies'): '[]',
      matchmakingSnapshotPrefsKey('p1', 'series'): '[]',
      matchmakingSnapshotPrefsKey('p10', 'movies'): '[]',
    });
  });

  tearDown(() async {
    await Hive.close();
    await dir.delete(recursive: true);
    restoreSecretStoreForTesting();
  });

  test('removes only the deleted profile data, not a profile sharing a prefix',
      () async {
    await seed('p1');
    await seed('p10');

    final failed = await purger.purge('p1');

    expect(failed, isEmpty);
    expect(await remaining('p1'), isEmpty);
    expect(await remaining('p10'), hasLength(9));
    expect(await baselines.read('user-1', 'p1', 'favorites'), isNull);
    expect(await baselines.read('user-1', 'p1', 'profile'), isNull);
    expect(await baselines.read('user-1', 'p10', 'favorites'), isNotNull);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys().where((k) => k.contains('p1_') || k.endsWith('p1')),
        isEmpty,);
    expect(prefs.containsKey('radio_favorites_p10'), isTrue);
    expect(prefs.containsKey('profile_pin_attempts_p10'), isTrue);
    expect(prefs.containsKey(matchmakingSnapshotPrefsKey('p10', 'movies')),
        isTrue,);
  });

  test('keeps legacy playback keys without profile prefix', () async {
    await Hive.box('playback_progress').put('legacy-media', '{}');
    await seed('p1');

    await purger.purge('p1');

    expect(Hive.box('playback_progress').keys, ['legacy-media']);
  });

  test('without a signed-in account it still purges local data', () async {
    await seed('p1');
    purger = ProfileDataPurger(
      favorites: FavoritesService(),
      recents: RecentlyWatchedService(),
      watched: WatchedEpisodesService(),
      playback: PlaybackProgressService(),
      mirrors: CloudSyncMirrorStore(),
      storage: StorageService(),
      pinGuard: ProfilePinGuard(),
      baselines: baselines,
      currentUid: () => null,
    );

    expect(await purger.purge('p1'), isEmpty);
    expect(await remaining('p1'), isEmpty);
  });

  test('rejects an unsafe profile id without touching anything', () async {
    await seed('p1');

    expect(await purger.purge(''), isNotEmpty);
    expect(await purger.purge('p1:movie'), isNotEmpty);
    expect(await remaining('p1'), isNotEmpty);
  });
}
