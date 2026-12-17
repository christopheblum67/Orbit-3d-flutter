import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:orbit_3d_flutter/core/utils/logger_service.dart';
import 'package:orbit_3d_flutter/core/utils/safe_async.dart';
import 'package:orbit_3d_flutter/models/subscription.dart';
import 'package:orbit_3d_flutter/services/storage_service.dart';
import 'package:orbit_3d_flutter/services/api_service.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/providers/recently_watched_provider.dart';

class SubscriptionsNotifier extends Notifier<List<Subscription>> {
  late StorageService _storage;
  Future<void>? _initialLoad;
  Future<void> _mutationTail = Future<void>.value();
  int _activationGeneration = 0;

  Future<T> _serializeMutation<T>(Future<T> Function() action) {
    final result = _mutationTail.then((_) => action());
    _mutationTail =
        result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return result;
  }

  @override
  List<Subscription> build() {
    _storage = ref.watch(storageServiceProvider);
    _initialLoad = _loadSubscriptions();
    return [];
  }

  Future<void> _ensureLoaded() async {
    if (_initialLoad != null) {
      await _initialLoad;
      _initialLoad = null;
    }
  }

  Future<void> _loadSubscriptions() async {
    await _storage.migrateFromSharedPreferences();
    final subs = await _storage.getSubscriptions();
    if (!ref.mounted) return;
    state = subs;
  }

  Future<void> reloadAfterCloudSync() => _serializeMutation(() async {
        await _ensureLoaded();
        _activationGeneration++;
        final subs = await _storage.getSubscriptions();
        if (!ref.mounted) return;
        state = subs;
        ref.invalidate(activeSubscriptionProvider);
      });

  Future<void> addSubscription(Subscription subscription) =>
      _serializeMutation(() async {
        await _ensureLoaded();
        _activationGeneration++;
        await _storage.saveSubscription(subscription);
        if (!ref.mounted) return;
        state = [...state, subscription];
        ref.invalidate(activeSubscriptionProvider);
        if (subscription.type == SubscriptionType.xtream &&
            subscription.isActive) {
          unawaited(refreshValidity(subscription.id));
        }
      });

  Future<void> updateSubscription(Subscription subscription) =>
      _serializeMutation(() async {
        await _ensureLoaded();
        _activationGeneration++;
        await _storage.saveSubscription(subscription);
        if (!ref.mounted) return;
        state = state
            .map((s) => s.id == subscription.id ? subscription : s)
            .toList();
        ref.invalidate(activeSubscriptionProvider);
        if (subscription.type == SubscriptionType.xtream &&
            subscription.isActive) {
          unawaited(refreshValidity(subscription.id));
        }
      });

  Future<void> deleteSubscription(String id) => _serializeMutation(() async {
        await _ensureLoaded();
        final wasActive = state.any((s) => s.id == id && s.isActive);
        _activationGeneration++;
        await _storage.deleteSubscription(id);
        if (!ref.mounted) return;
        var remaining = state.where((s) => s.id != id).toList();
        Subscription? next;
        if (wasActive && remaining.isNotEmpty) {
          next = remaining.first.copyWith(isActive: true);
          await _storage.saveSubscription(next);
          if (!ref.mounted) return;
          final promoted = next;
          remaining = [
            for (final s in remaining) s.id == promoted.id ? promoted : s,
          ];
        }
        state = remaining;
        ref.invalidate(activeSubscriptionProvider);
        if (!wasActive) return;
        if (next != null) {
          await _onActiveSubscriptionChanged(next);
        } else {
          _resetSubscriptionCaches(ref.read(apiServiceProvider));
        }
      });

  Future<void> setActive(String id) => _serializeMutation(() async {
        await _ensureLoaded();
        final previouslyActive = state.where((s) => s.isActive).firstOrNull?.id;
        final activated = state.where((s) => s.id == id).firstOrNull;
        if (activated == null) return;
        if (id != previouslyActive) _activationGeneration++;

        final subscriptions = state.map((s) {
          if (s.id == id) {
            return s.copyWith(isActive: true);
          } else if (s.isActive) {
            return s.copyWith(isActive: false);
          }
          return s;
        }).toList();

        for (final sub in subscriptions) {
          await _storage.saveSubscription(sub);
        }
        if (!ref.mounted) return;
        state = subscriptions;

        if (id == previouslyActive) return;
        await _onActiveSubscriptionChanged(activated);
      });

  Future<void> prepareActiveSubscriptionRestart(String id) =>
      _serializeMutation(() async {
        await _ensureLoaded();
        if (!state.any((sub) => sub.id == id && sub.isActive)) {
          throw StateError('Abonnement actif introuvable');
        }
        await _storage.flushSubscriptions();
      });

  Future<void> _onActiveSubscriptionChanged(Subscription activated) async {
    final api = ref.read(apiServiceProvider);
    _resetSubscriptionCaches(api);
    final lastRefresh = await loadLastRefresh(subscriptionId: activated.id);
    if (!ref.mounted) return;
    if (ref.read(activeSubscriptionProvider)?.id != activated.id) return;
    ref
        .read(lastRefreshTimestampProvider.notifier)
        .restoreTimestamp(lastRefresh);

    if (activated.type == SubscriptionType.xtream) {
      unawaited(refreshValidity(activated.id, api: api));
    }
  }

  void _resetSubscriptionCaches(ApiService api) {
    api.onSubscriptionChanged();

    ref.invalidate(activeSubscriptionProvider);

    // Les caches globaux ne sont pas dépendants de activeSubscriptionProvider.
    // Les vider ici garantit qu'aucune donnée ne traverse un changement de panel.
    ref.invalidate(liveChannelsAllProvider);
    ref.invalidate(liveChannelsProvider);
    ref.invalidate(moviesProvider);
    ref.invalidate(seriesProvider);
    ref.invalidate(replaysProvider);
    ref.invalidate(radioChannelsProvider);
    ref.invalidate(epgProgramsProvider);
    ref.invalidate(epgDataCacheProvider);
    ref.invalidate(recentlyWatchedProvider);
    replaysCache.invalidate();
    channelReplaysCache.invalidate();
    ref.invalidate(shortEpgCacheProvider);
    // Cache de l'EPG complet du rattrapage : même raison (indexé sur le
    // `stream_id`, partagé entre abonnements).
    ref.invalidate(catchUpEpgCacheProvider);
    // Outrepasse la règle des 30 min : on marque les données comme non
    // fraîches pour que `_refreshAll` (bouton « Mettre à jour ») soit
    // re-autorisé immédiatement après un changement d'abonnement.
    ref.read(lastRefreshTimestampProvider.notifier).setTimestamp(null);
  }

  Future<void> updateTestResult(
    String id,
    TestResultStatus status, {
    int? latencyMs,
    String? error,
  }) =>
      _serializeMutation(() async {
        await _ensureLoaded();
        final index = state.indexWhere((s) => s.id == id);
        if (index == -1) return;

        final updated = state[index].copyWith(
          lastTestedAt: DateTime.now(),
          lastTestResult: status,
          lastTestLatencyMs: latencyMs,
          lastTestError: error,
        );

        await _storage.saveSubscription(updated);
        if (!ref.mounted) return;
        state = [
          ...state.sublist(0, index),
          updated,
          ...state.sublist(index + 1),
        ];
      });

  /// Récupère la date d'expiration du compte (Xtream) et la persiste sur
  /// l'abonnement afin que `daysUntilExpiry` affiche une vraie valeur.
  /// Sans effet pour les playlists M3U (aucune validité serveur).
  Future<void> refreshValidity(String id, {ApiService? api}) async {
    try {
      await _ensureLoaded();
      if (!ref.mounted) return;
      final sub = state.where((s) => s.id == id).firstOrNull;
      if (sub == null || !sub.isActive) return;
      if (sub.type != SubscriptionType.xtream) return;

      final generation = _activationGeneration;
      final apiService = api ?? ApiService();
      final expiry = await apiService.fetchExpiration();
      if (!ref.mounted || expiry == null) return;
      await _serializeMutation(() async {
        if (!ref.mounted) return;
        final index = state.indexWhere((s) => s.id == id);
        if (index == -1) return;
        final current = state[index];
        if (!current.isActive ||
            generation != _activationGeneration ||
            current.type != sub.type ||
            current.baseUrl != sub.baseUrl ||
            current.username != sub.username ||
            current.password != sub.password ||
            current.validUntil == expiry) {
          return;
        }
        final updated = current.copyWith(validUntil: expiry);
        await _storage.saveSubscription(updated);
        if (!ref.mounted) return;
        state = [
          ...state.sublist(0, index),
          updated,
          ...state.sublist(index + 1),
        ];
        if (updated.isActive) ref.invalidate(activeSubscriptionProvider);
      });
    } catch (_) {
      // Ne doit JAMAIS remonter : `refreshValidity` est appelé en
      // fire-and-forget depuis `addSubscription`/`updateSubscription`, et un
      // oubli ici provoquerait une exception asynchrone non interceptée.
      LoggerService.instance.warning('refreshValidity failed');
    }
  }

  Future<void> testConnection(Subscription sub, {ApiService? api}) async {
    ref.read(subscriptionsTestingProvider.notifier).set({
      ...ref.read(subscriptionsTestingProvider),
      sub.id,
    });
    final apiService = api ?? ApiService();
    final stopwatch = Stopwatch()..start();

    final result = await safeAsync<void>(
      () async {
        if (sub.type == SubscriptionType.xtream) {
          if (sub.baseUrl == null ||
              sub.username == null ||
              sub.password == null) {
            throw Exception('Configuration Xtream incomplète');
          }
          final url =
              buildXtreamTestUrl(sub.baseUrl!, sub.username!, sub.password!);
          final response = await apiService.get(url);
          final data = response.data;
          if (data is Map) {
            final info = data['user_info'];
            final auth = info is Map ? info['auth'] : data['auth'];
            if (auth == 0 || auth == '0' || auth == false) {
              throw Exception('invalid credentials');
            }
          }
        } else {
          if (sub.m3uUrl == null || sub.m3uUrl!.trim().isEmpty) {
            throw Exception('URL M3U manquante');
          }
          final playlist = await apiService.fetchM3uPlaylist(sub.m3uUrl!);
          if (playlist.channels.isEmpty &&
              playlist.radios.isEmpty &&
              playlist.movies.isEmpty &&
              playlist.series.isEmpty) {
            throw const FormatException('Playlist M3U invalide ou vide');
          }
        }
      },
      context: 'SubscriptionsNotifier.testConnection',
    );

    try {
      stopwatch.stop();
      if (result.isSuccess) {
        await updateTestResult(
          sub.id,
          TestResultStatus.success,
          latencyMs: stopwatch.elapsedMilliseconds,
        );
        // Après un test réussi, rafraîchit la date d'expiration (Xtream).
        if (sub.type == SubscriptionType.xtream &&
            state.any((item) => item.id == sub.id && item.isActive)) {
          await refreshValidity(sub.id, api: apiService);
        }
      } else {
        final errorMessage = result.errorOrNull?.originalError?.toString() ??
            result.errorOrNull.toString();
        await updateTestResult(
          sub.id,
          TestResultStatus.error,
          latencyMs: stopwatch.elapsedMilliseconds,
          error: errorMessage,
        );
      }
    } finally {
      // Un `finally` s'exécute aussi sur le chemin d'exception, donc après
      // n'importe lequel des `await` ci-dessus : si le notifier a été
      // disposé entre-temps, ces deux lectures de `ref` levaient.
      if (ref.mounted) {
        final current = ref.read(subscriptionsTestingProvider);
        ref
            .read(subscriptionsTestingProvider.notifier)
            .set({...current}..remove(sub.id));
      }
    }
  }

  static String buildXtreamTestUrl(
    String baseUrl,
    String username,
    String password,
  ) {
    final uri = Uri.parse(baseUrl.trim().replaceAll(RegExp(r'/+$'), ''));
    final segments = [
      ...uri.pathSegments.where((s) => s.isNotEmpty),
      'player_api.php',
    ];
    return uri.replace(
      pathSegments: segments,
      queryParameters: {
        'username': username,
        'password': password,
        'action': 'get_live_streams',
      },
    ).toString();
  }
}

final subscriptionsProvider =
    NotifierProvider<SubscriptionsNotifier, List<Subscription>>(
  SubscriptionsNotifier.new,
);

final activeSubscriptionProvider = Provider<Subscription?>((ref) {
  final storage = ref.watch(storageServiceProvider);
  // Load synchronously from Hive (fast, synchronous)
  return storage.getActiveSubscriptionSync();
});

final subscriptionsTestingProvider =
    NotifierProvider<SubscriptionsTestingNotifier, Set<String>>(
  SubscriptionsTestingNotifier.new,
);

class SubscriptionsTestingNotifier extends Notifier<Set<String>> {
  @override
  Set<String> build() => const {};

  void set(Set<String> value) => state = value;
}
