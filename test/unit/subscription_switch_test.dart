import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_3d_flutter/models/channel.dart';
import 'package:orbit_3d_flutter/models/epg_program.dart';
import 'package:orbit_3d_flutter/models/replay_item.dart';
import 'package:orbit_3d_flutter/models/subscription.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/services/api_service.dart';
import 'package:orbit_3d_flutter/services/storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemoryStorageService extends StorageService {
  _MemoryStorageService(this.subscriptions);

  final List<Subscription> subscriptions;

  @override
  Future<void> migrateFromSharedPreferences() async {}

  @override
  Future<List<Subscription>> getSubscriptions() async => subscriptions;

  @override
  Future<void> saveSubscription(Subscription subscription) async {
    final index = subscriptions.indexWhere(
      (item) => item.id == subscription.id,
    );
    if (index == -1) {
      subscriptions.add(subscription);
    } else {
      subscriptions[index] = subscription;
    }
  }

  @override
  Subscription? getActiveSubscriptionSync() {
    for (final subscription in subscriptions) {
      if (subscription.isActive) return subscription;
    }
    return null;
  }
}

class _DelayedReplayApi extends ApiService {
  final started = Completer<void>();
  final result = Completer<List<ReplayItem>>();
  final completed = Completer<void>();

  @override
  Future<List<ReplayItem>> fetchChannelReplays(Channel channel) {
    started.complete();
    return result.future.whenComplete(completed.complete);
  }
}

class _DelayedCatchUpApi extends ApiService {
  final started = Completer<void>();
  final oldResult = Completer<List<EPGProgram>>();
  int calls = 0;

  @override
  Future<List<EPGProgram>> fetchChannelCatchUpPrograms(Channel channel) {
    calls++;
    if (calls == 1) {
      started.complete();
      return oldResult.future;
    }
    return Future.value([_program('new')]);
  }
}

class _DelayedExpiryApi extends ApiService {
  final started = Completer<void>();
  final expiry = Completer<DateTime?>();

  @override
  Future<DateTime?> fetchExpiration() {
    started.complete();
    return expiry.future;
  }
}

class _BlockingStorageService extends _MemoryStorageService {
  _BlockingStorageService(super.subscriptions);

  final writeStarted = Completer<void>();
  final releaseWrite = Completer<void>();

  @override
  Future<void> saveSubscription(Subscription subscription) async {
    if (subscription.id == 'old' &&
        !subscription.isActive &&
        !writeStarted.isCompleted) {
      writeStarted.complete();
      await releaseWrite.future;
    }
    await super.saveSubscription(subscription);
  }
}

EPGProgram _program(String title) {
  final now = DateTime.now();
  return EPGProgram(
    channelId: '42',
    title: title,
    description: '',
    start: now.subtract(const Duration(hours: 2)),
    end: now.subtract(const Duration(hours: 1)),
  );
}

Subscription _subscription(
  String id, {
  required bool active,
  SubscriptionType type = SubscriptionType.m3u,
}) =>
    Subscription(
      id: id,
      name: id,
      type: type,
      baseUrl: type == SubscriptionType.xtream ? 'https://$id.example' : null,
      username: type == SubscriptionType.xtream ? 'user' : null,
      password: type == SubscriptionType.xtream ? 'password' : null,
      m3uUrl:
          type == SubscriptionType.m3u ? 'https://$id.example/list.m3u' : null,
      isActive: active,
      createdAt: DateTime(2026),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    replaysCache.invalidate();
    channelReplaysCache.invalidate();
  });

  test('une validité tardive ne réactive pas un ancien abonnement', () async {
    final storage = _MemoryStorageService([
      _subscription('old', active: true, type: SubscriptionType.xtream),
      _subscription('new', active: false),
    ]);
    final api = _DelayedExpiryApi();
    final container = ProviderContainer(overrides: [
      storageServiceProvider.overrideWithValue(storage),
      apiServiceProvider.overrideWithValue(api),
    ],);
    addTearDown(container.dispose);
    final notifier = container.read(subscriptionsProvider.notifier);
    await notifier.reloadAfterCloudSync();
    final validation = notifier.refreshValidity('old', api: api);
    await api.started.future;
    await notifier.setActive('new');
    api.expiry.complete(DateTime(2030));
    await validation;
    expect(container.read(activeSubscriptionProvider)?.id, 'new');
    expect(storage.subscriptions.where((sub) => sub.isActive).map((s) => s.id),
        ['new'],);
    expect(storage.subscriptions.first.validUntil, isNull);
  });

  test('la validité attend la fin de la bascule en cours', () async {
    final storage = _BlockingStorageService([
      _subscription('old', active: true, type: SubscriptionType.xtream),
      _subscription('new', active: false),
    ]);
    final api = _DelayedExpiryApi();
    final container = ProviderContainer(overrides: [
      storageServiceProvider.overrideWithValue(storage),
      apiServiceProvider.overrideWithValue(api),
    ],);
    addTearDown(container.dispose);
    final notifier = container.read(subscriptionsProvider.notifier);
    await notifier.reloadAfterCloudSync();
    final validation = notifier.refreshValidity('old', api: api);
    await api.started.future;
    final switching = notifier.setActive('new');
    await storage.writeStarted.future;
    api.expiry.complete(DateTime(2030));
    await Future<void>.delayed(Duration.zero);
    storage.releaseWrite.complete();
    await switching;
    await validation;
    expect(container.read(activeSubscriptionProvider)?.id, 'new');
    expect(storage.subscriptions.where((sub) => sub.isActive).map((s) => s.id),
        ['new'],);
    expect(storage.subscriptions.first.validUntil, isNull);
  });

  test('une validité de compte modifié est ignorée', () async {
    final old =
        _subscription('old', active: true, type: SubscriptionType.xtream);
    final storage =
        _MemoryStorageService([old, _subscription('new', active: false)]);
    final api = _DelayedExpiryApi();
    final container = ProviderContainer(overrides: [
      storageServiceProvider.overrideWithValue(storage),
      apiServiceProvider.overrideWithValue(api),
    ],);
    addTearDown(container.dispose);
    final notifier = container.read(subscriptionsProvider.notifier);
    await notifier.reloadAfterCloudSync();
    final validation = notifier.refreshValidity('old', api: api);
    await api.started.future;
    await notifier.setActive('new');
    final edited = storage.subscriptions.first.copyWith(username: 'different');
    await notifier.updateSubscription(edited);
    api.expiry.complete(DateTime(2030));
    await validation;
    expect(storage.subscriptions.first.username, 'different');
    expect(storage.subscriptions.first.validUntil, isNull);
    expect(container.read(activeSubscriptionProvider)?.id, 'new');
  });

  test('le changement recharge le catalogue et invalide les caches', () async {
    final storage = _MemoryStorageService([
      _subscription('old', active: true),
      _subscription('new', active: false),
    ]);
    final api = ApiService();
    var channelLoads = 0;
    api.rateLimiter.onRateLimited(null);
    expect(api.rateLimiter.isCoolingDown, isTrue);

    final container = ProviderContainer(
      overrides: [
        storageServiceProvider.overrideWithValue(storage),
        apiServiceProvider.overrideWithValue(api),
        liveChannelsProvider.overrideWith((ref) async {
          channelLoads++;
          return <Channel>[];
        }),
      ],
    );
    addTearDown(container.dispose);

    final channelSubscription = container.listen(
      liveChannelsProvider,
      (_, __) {},
    );
    await container.read(liveChannelsProvider.future);
    expect(channelLoads, 1);

    final staleShortEpg = container.read(shortEpgCacheProvider)
      ..put('channel-id', const []);
    final staleCatchUp = container.read(catchUpEpgCacheProvider)
      ..put('channel-id', [_program('old')]);
    final staleEpgData = container.read(epgDataCacheProvider);
    container
        .read(lastRefreshTimestampProvider.notifier)
        .setTimestamp(DateTime(2026, 1, 1));
    await replaysCache.fetch(() async => const []);
    channelReplaysCache.put('channel-id', const []);

    expect(staleShortEpg.length, 1);
    expect(replaysCache.peek, isNotNull);
    expect(channelReplaysCache.peek('channel-id'), isNotNull);

    await container.read(subscriptionsProvider.notifier).setActive('new');
    await Future<void>.delayed(Duration.zero);
    await container.read(liveChannelsProvider.future);

    expect(
      container.read(subscriptionsProvider).map((item) => item.isActive),
      [false, true],
    );
    expect(channelLoads, 2);
    expect(container.read(activeSubscriptionProvider)?.id, 'new');
    expect(container.read(lastRefreshTimestampProvider), isNull);
    expect(api.rateLimiter.isCoolingDown, isFalse);
    expect(replaysCache.peek, isNull);
    expect(channelReplaysCache.peek('channel-id'), isNull);
    expect(
      identical(container.read(shortEpgCacheProvider), staleShortEpg),
      isFalse,
    );
    expect(container.read(shortEpgCacheProvider).get('channel-id'), isNull);
    expect(container.read(catchUpEpgCacheProvider), isNot(same(staleCatchUp)));
    expect(staleCatchUp.get('channel-id'), isNull);
    expect(container.read(catchUpEpgCacheProvider).get('channel-id'), isNull);
    expect(
      identical(container.read(epgDataCacheProvider), staleEpgData),
      isFalse,
    );
    channelSubscription.close();
  });

  test('le cache catch-up suit les modifications et la synchronisation',
      () async {
    final storage = _MemoryStorageService([
      _subscription('old', active: true),
      _subscription('new', active: false),
    ]);
    final container = ProviderContainer(
      overrides: [storageServiceProvider.overrideWithValue(storage)],
    );
    addTearDown(container.dispose);
    final notifier = container.read(subscriptionsProvider.notifier);
    await notifier.reloadAfterCloudSync();

    final firstCache = container.read(catchUpEpgCacheProvider)
      ..put('42', [_program('old')]);
    final edited = _subscription('old', active: true)
        .copyWith(m3uUrl: 'https://other.example/playlist');
    await notifier.updateSubscription(edited);
    final editedCache = container.read(catchUpEpgCacheProvider);
    expect(editedCache, isNot(same(firstCache)));
    expect(editedCache.get('42'), isNull);

    editedCache.put('42', [_program('edited')]);
    storage.subscriptions[0] = edited.copyWith(isActive: false);
    storage.subscriptions[1] = _subscription('new', active: true);
    await notifier.reloadAfterCloudSync();
    expect(container.read(activeSubscriptionProvider)?.id, 'new');
    final syncedCache = container.read(catchUpEpgCacheProvider);
    expect(syncedCache, isNot(same(editedCache)));
    expect(syncedCache.get('42'), isNull);
  });

  test('une réponse catch-up ancienne ne contamine pas le nouvel abonnement',
      () async {
    final storage = _MemoryStorageService([
      _subscription('old', active: true),
      _subscription('new', active: false),
    ]);
    final api = _DelayedCatchUpApi();
    final channel = Channel(
      id: '42',
      name: 'Channel',
      logoUrl: '',
      streamUrl: '',
      group: '',
    );
    final container = ProviderContainer(
      overrides: [
        storageServiceProvider.overrideWithValue(storage),
        apiServiceProvider.overrideWithValue(api),
        liveChannelsProvider.overrideWith((ref) async => [channel]),
      ],
    );
    addTearDown(container.dispose);
    final listener = container.listen(channelCatchUpProvider('42'), (_, __) {});
    addTearDown(listener.close);
    final oldFuture = container.read(channelCatchUpProvider('42').future);
    unawaited(oldFuture.then<void>((_) {}, onError: (Object _) {}));
    await api.started.future;

    await container.read(subscriptionsProvider.notifier).setActive('new');
    final current = await container.read(channelCatchUpProvider('42').future);
    expect(current.single.title, 'new');
    api.oldResult.complete([_program('old')]);
    await Future<void>.delayed(Duration.zero);
    expect(
      container.read(catchUpEpgCacheProvider).get('42')!.single.title,
      'new',
    );
  });

  test('la bascule restaure uniquement la date du nouvel abonnement', () async {
    final when = DateTime(2026, 1, 2);
    await persistLastRefresh(when, subscriptionId: 'new');
    final storage = _MemoryStorageService([
      _subscription('old', active: true),
      _subscription('new', active: false),
    ]);
    final container = ProviderContainer(
      overrides: [storageServiceProvider.overrideWithValue(storage)],
    );
    addTearDown(container.dispose);
    await container.read(subscriptionsProvider.notifier).setActive('new');
    expect(container.read(lastRefreshTimestampProvider), when);
    await container.read(subscriptionsProvider.notifier).setActive('old');
    expect(container.read(lastRefreshTimestampProvider), isNull);
  });

  test('la bascule ne rejoint pas une requête bloquée sur l’ancien abonnement',
      () async {
    final storage = _MemoryStorageService([
      _subscription('old', active: true),
      _subscription('new', active: false),
    ]);
    final api = ApiService();
    final oldTarget = Completer<int>();
    final previous = api.singleFlightForTest<int>(
      'live_channels',
      () => oldTarget.future,
    );
    final container = ProviderContainer(
      overrides: [
        storageServiceProvider.overrideWithValue(storage),
        apiServiceProvider.overrideWithValue(api),
      ],
    );
    addTearDown(container.dispose);

    await container.read(subscriptionsProvider.notifier).setActive('new');

    final current = await api.singleFlightForTest<int>(
      'live_channels',
      () async => 2,
    );
    expect(current, 2);

    oldTarget.complete(1);
    expect(await previous, 1);
    expect(api.inFlightCount, 0);
  });

  test('une réponse replay ancienne ne survit pas à la bascule', () async {
    final storage = _MemoryStorageService([
      _subscription('old', active: true),
      _subscription('new', active: false),
    ]);
    final api = _DelayedReplayApi();
    final channel = Channel(
      id: '42',
      name: 'Channel',
      logoUrl: '',
      streamUrl: '',
      group: '',
    );
    final container = ProviderContainer(
      overrides: [
        storageServiceProvider.overrideWithValue(storage),
        apiServiceProvider.overrideWithValue(api),
        liveChannelsProvider.overrideWith((ref) async => [channel]),
      ],
    );
    addTearDown(container.dispose);
    final listener = container.listen(channelReplaysProvider('42'), (_, __) {});
    final oldResult = container.read(channelReplaysProvider('42').future);
    await api.started.future;
    final disposed = expectLater(
      oldResult,
      throwsA(
        predicate(
          (e) =>
              e is StateError ||
              e.runtimeType.toString() == 'ProviderDisposedException',
        ),
      ),
    );
    listener.close();
    await container.read(subscriptionsProvider.notifier).setActive('new');
    await disposed;
    final old = ReplayItem(
      id: 'old',
      title: 'Old',
      streamUrl: '',
      startTime: '',
      endTime: '',
    );
    api.result.complete([old]);
    await api.completed.future;
    await Future<void>.delayed(Duration.zero);
    expect(channelReplaysCache.peek('42'), isNull);
  });

  test(
    'un abonnement inconnu ou déjà actif ne déclenche pas de bascule',
    () async {
      final storage = _MemoryStorageService([
        _subscription('active', active: true),
        _subscription('other', active: false),
      ]);
      final container = ProviderContainer(
        overrides: [storageServiceProvider.overrideWithValue(storage)],
      );
      addTearDown(container.dispose);

      final notifier = container.read(subscriptionsProvider.notifier);
      await notifier.setActive('missing');
      expect(
        container.read(subscriptionsProvider).map((item) => item.isActive),
        [true, false],
      );

      final api = container.read(apiServiceProvider);
      api.rateLimiter.onRateLimited(null);
      await notifier.setActive('active');
      expect(api.rateLimiter.isCoolingDown, isTrue);
      expect(container.read(activeSubscriptionProvider)?.id, 'active');
    },
  );
}
