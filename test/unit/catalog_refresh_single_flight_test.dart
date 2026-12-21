import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_3d_flutter/core/services/refresh_steps_controller.dart';
import 'package:orbit_3d_flutter/features/startup/refresh_progress_screen.dart';
import 'package:orbit_3d_flutter/models/channel.dart';
import 'package:orbit_3d_flutter/models/epg_program.dart';
import 'package:orbit_3d_flutter/models/movie.dart';
import 'package:orbit_3d_flutter/models/series.dart';
import 'package:orbit_3d_flutter/models/subscription.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/services/api_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _EmptyEpgCache extends EPGDataCache {
  @override
  Future<List<EPGProgram>> loadFull(
    ApiService api, {
    bool forceRefresh = false,
  }) async =>
      [];
}

Channel _channel() =>
    Channel(id: '1', name: 'Test', logoUrl: '', streamUrl: '', group: '');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Subscription subscription;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    subscription = Subscription(
      id: 'subscription',
      name: 'Subscription',
      type: SubscriptionType.xtream,
      baseUrl: 'https://example.test',
      username: 'user',
      password: 'pass',
      createdAt: DateTime(2026),
    );
  });

  ProviderContainer containerWith({
    required List<String> order,
    Future<List<Series>> Function()? series,
    Completer<List<Channel>>? live,
  }) {
    final container = ProviderContainer(overrides: [
      activeSubscriptionProvider.overrideWithValue(subscription),
      lastRefreshTimestampProvider.overrideWithBuild((ref, notifier) => null),
      liveChannelsProvider.overrideWith((ref) {
        order.add('live');
        return live?.future ?? Future.value([_channel()]);
      }),
      seriesProvider.overrideWith((ref) async {
        order.add('series');
        if (series == null) return <Series>[];
        return series();
      }),
      moviesProvider.overrideWith((ref) async {
        order.add('movies');
        return <Movie>[];
      }),
      radioChannelsProvider.overrideWith((ref) async => []),
      replaysProvider.overrideWith((ref) async {
        order.add('replay');
        return [];
      }),
      epgDataCacheProvider.overrideWithValue(_EmptyEpgCache()),
    ],);
    addTearDown(container.dispose);
    return container;
  }

  test('séries avant films, horodatage et alerte quand tout a répondu',
      () async {
    final order = <String>[];
    final container = containerWith(order: order);

    final responded = await runSilentRefresh(
      container: container,
      isMounted: () => true,
    );

    expect(responded, isTrue);
    // Le Replay se charge à la demande : jamais pendant une mise à jour.
    expect(order, ['live', 'series', 'movies']);
    expect(container.read(lastRefreshTimestampProvider), isNotNull);
    final status = container.read(refreshStatusProvider);
    expect(status.running, isFalse);
    expect(status.hasProblem, isFalse);
  });

  test('un catalogue en échec : pas d’horodatage, alerte sur la source',
      () async {
    final container = containerWith(
      order: [],
      series: () async => throw StateError('panne'),
    );

    final responded = await runSilentRefresh(
      container: container,
      isMounted: () => true,
    );

    expect(responded, isTrue);
    expect(container.read(lastRefreshTimestampProvider), isNull);
    expect(
      container.read(refreshStatusProvider).problemSteps,
      {StartupStep.series},
    );
  });

  test('aucune source n’a répondu : alerte sur les trois catalogues', () async {
    final container = containerWith(
      order: [],
      live: Completer<List<Channel>>()..complete(const <Channel>[]),
    );

    final responded = await runSilentRefresh(
      container: container,
      isMounted: () => true,
    );

    expect(responded, isFalse);
    expect(container.read(lastRefreshTimestampProvider), isNull);
    expect(
      container.read(refreshStatusProvider).problemSteps,
      {StartupStep.live, StartupStep.series, StartupStep.movies},
    );
  });

  test('un second appel rejoint la mise à jour en cours', () async {
    final order = <String>[];
    final live = Completer<List<Channel>>();
    final container = containerWith(order: order, live: live);

    final first = runSilentRefresh(container: container, isMounted: () => true);
    expect(isCatalogRefreshRunning(container), isTrue);
    expect(container.read(refreshStatusProvider).running, isTrue);
    final second =
        runSilentRefresh(container: container, isMounted: () => true);
    expect(identical(first, second), isTrue);

    live.complete([_channel()]);
    expect(await first, isTrue);
    expect(order.where((step) => step == 'live'), hasLength(1));
    expect(isCatalogRefreshRunning(container), isFalse);

    // Une fois terminée, une nouvelle mise à jour repart normalement.
    final third = await runSilentRefresh(
      container: container,
      isMounted: () => true,
    );
    expect(third, isTrue);
  });
}
