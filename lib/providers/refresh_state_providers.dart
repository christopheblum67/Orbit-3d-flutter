import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:orbit_3d_flutter/core/services/refresh_steps_controller.dart'
    show StartupStep;
import 'package:orbit_3d_flutter/core/utils/safe_async.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Horodatage de la dernière mise à jour des flux, persisté.
final lastRefreshTimestampProvider =
    NotifierProvider<LastRefreshTimestampNotifier, DateTime?>(
  LastRefreshTimestampNotifier.new,
);

/// État de la mise à jour des catalogues : en cours, ou sources qui ont échoué
/// lors de la dernière tentative. Alimente l'alerte de l'accueil quand aucune
/// mise à jour n'a rafraîchi les données.
class RefreshStatus {
  const RefreshStatus({
    this.running = false,
    this.problemSteps = const <StartupStep>{},
  });

  final bool running;

  /// Sources (live, films, séries) non rafraîchies par la dernière tentative.
  final Set<StartupStep> problemSteps;

  bool get hasProblem => problemSteps.isNotEmpty;
}

final refreshStatusProvider =
    NotifierProvider<RefreshStatusNotifier, RefreshStatus>(
  RefreshStatusNotifier.new,
);

class RefreshStatusNotifier extends Notifier<RefreshStatus> {
  @override
  RefreshStatus build() => const RefreshStatus();

  void started() =>
      state = RefreshStatus(running: true, problemSteps: state.problemSteps);

  /// Fin d'une tentative : [problems] vide = les données ont bien été
  /// rafraîchies, l'alerte disparaît.
  void finished(Set<StartupStep> problems) =>
      state = RefreshStatus(problemSteps: problems);

  /// Tentative abandonnée (écran quitté, abonnement changé) : on garde le
  /// dernier verdict connu.
  void aborted() => state = RefreshStatus(problemSteps: state.problemSteps);
}

/// Prochaine échéance d'une mise à jour silencieuse automatique : un retour sur
/// l'accueil ne doit pas relancer un lot déjà tenté, ni un lot en échec.
final silentRefreshRetryProvider =
    NotifierProvider<SilentRefreshRetryNotifier, DateTime?>(
  SilentRefreshRetryNotifier.new,
);

class SilentRefreshRetryNotifier extends Notifier<DateTime?> {
  @override
  DateTime? build() => null;

  bool get isDeferred {
    final until = state;
    return until != null && DateTime.now().isBefore(until);
  }

  void deferBy(Duration delay) => state = DateTime.now().add(delay);
}

/// Démarrage rapide : réglage commun à l'appareil (et non au profil). L'écran
/// de démarrage s'affiche avant le choix du profil et la mise à jour concerne
/// l'abonnement entier : un réglage par profil dépendait du dernier profil
/// ouvert et semblait ne jamais « tenir ».
final quickStartProvider = NotifierProvider<QuickStartNotifier, bool>(
  QuickStartNotifier.new,
);

class QuickStartNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  Future<void> setEnabled(bool enabled) async {
    state = enabled;
    await persistQuickStartPreference(enabled);
  }
}

final startupRefreshAttemptProvider =
    NotifierProvider<StartupRefreshAttemptNotifier, bool>(
  StartupRefreshAttemptNotifier.new,
);

class StartupRefreshAttemptNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void markCompleted() => state = true;

  bool consume() {
    final attempted = state;
    state = false;
    return attempted;
  }
}

class LastRefreshTimestampNotifier extends Notifier<DateTime?> {
  @override
  DateTime? build() => null;

  /// Met à jour l'horodatage affiché et le persiste sans bloquer l'affichage.
  void setTimestamp(DateTime? value, {String? subscriptionId}) {
    state = value;
    if (value == null) return;
    unawaited(persistLastRefresh(value, subscriptionId: subscriptionId));
  }

  void restoreTimestamp(DateTime? value) => state = value;
}

Future<void> persistQuickStartPreference(bool enabled) async {
  await safeAsync<void>(
    () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_quickStartKey, enabled);
    },
    context: 'persistQuickStartPreference',
  );
}

/// Dernier réglage « démarrage rapide » connu : le splash s'affiche avant le
/// choix du profil, il ne peut donc pas lire le profil lui-même.
Future<bool> loadQuickStartPreference() async =>
    await loadStoredQuickStart() ?? false;

/// Réglage enregistré, ou `null` s'il n'a jamais été écrit (migration depuis
/// l'ancien réglage par profil).
Future<bool?> loadStoredQuickStart() async {
  final result = await safeAsync<bool?>(
    () async {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_quickStartKey);
    },
    context: 'loadQuickStartPreference',
  );
  return result.valueOrNull;
}

const _quickStartKey = 'orbit_quick_start_last_profile';

String _refreshTimestampKey(String? subscriptionId) => subscriptionId == null
    ? 'orbit_last_refresh'
    : 'orbit_last_refresh_${base64Url.encode(utf8.encode(subscriptionId))}';

Future<void> persistLastRefresh(
  DateTime timestamp, {
  String? subscriptionId,
}) async {
  final result = await safeAsync<void>(
    () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _refreshTimestampKey(subscriptionId),
        timestamp.toIso8601String(),
      );
    },
    context: 'persistLastRefresh',
  );
  return result.valueOrNull;
}

Future<DateTime?> loadLastRefresh({String? subscriptionId}) async {
  final result = await safeAsync<DateTime?>(
    () async {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_refreshTimestampKey(subscriptionId));
      if (raw == null || raw.isEmpty) return null;
      return DateTime.tryParse(raw);
    },
    context: 'loadLastRefresh',
  );
  return result.valueOrNull;
}
