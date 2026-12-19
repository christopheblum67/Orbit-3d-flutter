const subscriptionRefreshInterval = Duration(hours: 8);

/// Délai minimal entre deux mises à jour demandées au bouton ↻ : une demande
/// explicite ne doit plus être ignorée pendant 8 h (les nouveautés d'un
/// fournisseur n'apparaissaient alors que le lendemain).
const manualRefreshCooldown = Duration(minutes: 15);

/// Au-delà, l'accueil signale que les données ne sont plus rafraîchies
/// (trois intervalles de mise à jour automatique sans aucun succès).
const staleDataWarningAge = Duration(hours: 24);

bool isManualRefreshCoolingDown(DateTime? timestamp, {DateTime? now}) {
  if (timestamp == null) return false;
  final age = (now ?? DateTime.now()).difference(timestamp);
  return !age.isNegative && age < manualRefreshCooldown;
}

/// Mesure du démarrage : ignore le garde-fou de fraîcheur.
const _forceStartupRefresh = bool.fromEnvironment('FORCE_STARTUP_REFRESH');

bool isSubscriptionRefreshFresh(DateTime? timestamp, {DateTime? now}) {
  if (_forceStartupRefresh || timestamp == null) return false;
  final age = (now ?? DateTime.now()).difference(timestamp);
  return !age.isNegative && age < subscriptionRefreshInterval;
}
