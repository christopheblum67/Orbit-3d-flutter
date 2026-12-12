import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_3d_flutter/models/favorite_entry.dart';
import 'package:orbit_3d_flutter/models/recent_entry.dart';
import 'package:orbit_3d_flutter/models/user_profile.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/providers/recently_watched_provider.dart';
import 'package:orbit_3d_flutter/services/recently_watched_service.dart';

class _SlowService extends RecentlyWatchedService {
  final loads = <String, Completer<List<RecentEntry>>>{};

  @override
  Future<List<RecentEntry>> loadForProfile(String profileId) {
    return (loads[profileId] = Completer<List<RecentEntry>>()).future;
  }
}

UserProfile _profile(String id) => UserProfile(
      id: id,
      firstName: id,
      dateOfBirth: DateTime(2000),
      gender: 'male',
      favoriteGenres: const [],
    );

RecentEntry _entry(String profileId) => RecentEntry(
      type: ContentType.vod,
      id: '1',
      title: 'Title $profileId',
      profileId: profileId,
      watchedAt: DateTime(2026),
    );

void main() {
  test('a slow load for the previous profile never overwrites the new one',
      () async {
    final service = _SlowService();
    final container = ProviderContainer(overrides: [
      recentlyWatchedServiceProvider.overrideWithValue(service),
      currentProfileProvider.overrideWithBuild((ref, n) => _profile('a')),
          ],);
    addTearDown(container.dispose);
    container.listen(recentlyWatchedProvider, (_, __) {});
    await Future<void>.delayed(Duration.zero);

    container.read(currentProfileProvider.notifier).state = _profile('b');
    await Future<void>.delayed(Duration.zero);

    service.loads['b']!.complete([_entry('b')]);
    await Future<void>.delayed(Duration.zero);
    service.loads['a']!.complete([_entry('a')]);
    await Future<void>.delayed(Duration.zero);

    final keys = container.read(recentlyWatchedProvider).keys;
    expect(keys, [_entry('b').key]);
  });
}
