import 'package:orbit_3d_flutter/core/utils/app_log.dart';
import 'package:orbit_3d_flutter/core/utils/startup_trace.dart';

/// Mesures de chargement des images (posters), journalisées toutes les 10
/// puis 40 images : latence placeholder → image, part servie sans attente,
/// erreurs, tuiles abandonnées, et côté réseau délai avant les en-têtes, poids
/// reçu et nombre maximal de requêtes simultanées. Aucune URL n'est
/// journalisée ; seule la nature de l'URL (TMDB redimensionnée ou non) l'est.
///
/// Actives par défaut (coût négligeable) ; `--dart-define=POSTER_METRICS=false`
/// les coupe.
class PosterMetrics {
  PosterMetrics._();

  static const bool enabled =
      bool.fromEnvironment('POSTER_METRICS', defaultValue: true);

  static final List<int> _latenciesMs = [];
  static int _immediate = 0;
  static int _errors = 0;
  static int _disposedBeforeLoad = 0;
  static int _deferred = 0;
  static int _batches = 0;
  static int _shownTotal = 0;

  static final List<int> _ttfbMs = [];
  static int _fetchBytes = 0;
  static int _fetchWithLength = 0;
  static int _fetchFailed = 0;
  static int _inFlight = 0;
  static int _inFlightMax = 0;
  static int _urlTmdbResized = 0;
  static int _urlTmdbSmall = 0;
  static int _urlOther = 0;

  /// Tuile dont le chargement a été retardé pendant un scroll rapide.
  static void recordDeferred() => _deferred++;

  /// Image affichée sans passer par le placeholder (cache mémoire/disque rapide).
  static void recordImmediate() {
    _immediate++;
    _shown();
    _maybeReport();
  }

  static void recordLoaded(int latencyMs) {
    _latenciesMs.add(latencyMs);
    _shown();
    _maybeReport();
  }

  static void recordError() {
    _errors++;
    _maybeReport();
  }

  /// Tuile sortie de l'écran avant la fin du chargement (scroll rapide).
  static void recordAbandoned() {
    _disposedBeforeLoad++;
  }

  /// Nature de l'URL demandée : [resized] quand la vignette TMDB remplace
  /// l'original, [tmdb] pour une image TMDB déjà petite, sinon source externe.
  static void recordUrlKind(String url, String effectiveUrl) {
    if (effectiveUrl != url) {
      _urlTmdbResized++;
    } else if (url.contains('image.tmdb.org')) {
      _urlTmdbSmall++;
    } else {
      _urlOther++;
    }
  }

  static void fetchStarted() {
    _inFlight++;
    if (_inFlight > _inFlightMax) _inFlightMax = _inFlight;
  }

  static void fetchFailed() {
    _inFlight--;
    _fetchFailed++;
  }

  static void fetchHeaders(int ttfbMs, int? contentLength) {
    _inFlight--;
    _ttfbMs.add(ttfbMs);
    if (contentLength != null && contentLength > 0) {
      _fetchBytes += contentLength;
      _fetchWithLength++;
    }
    if (_ttfbMs.length % 20 == 0) _reportFetch();
  }

  static void _shown() {
    _shownTotal++;
    if (_shownTotal == 1) StartupTrace.mark('first_image');
    if (_shownTotal == 10) StartupTrace.mark('images_10');
    if (_shownTotal == 30) StartupTrace.mark('images_30');
  }

  static int _pct(List<int> sorted, double p) =>
      sorted.isEmpty ? 0 : sorted[((sorted.length - 1) * p).round()];

  static void _maybeReport() {
    final total = _immediate + _errors + _latenciesMs.length;
    final every = _batches < 4 ? 10 : 40;
    if (total == 0 || total % every != 0) return;
    _batches++;
    final sorted = [..._latenciesMs]..sort();
    logDiag(
      'PosterMetrics total=$total immediat=$_immediate '
      'charges=${sorted.length} erreurs=$_errors '
      'abandonnes=$_disposedBeforeLoad differes=$_deferred '
      'p50=${_pct(sorted, 0.5)}ms p90=${_pct(sorted, 0.9)}ms '
      'max=${sorted.isEmpty ? 0 : sorted.last}ms '
      'urls(tmdbReduit=$_urlTmdbResized tmdbPetit=$_urlTmdbSmall '
      'autre=$_urlOther)',
    );
    _latenciesMs.clear();
    _immediate = 0;
    _errors = 0;
    _disposedBeforeLoad = 0;
    _deferred = 0;
    _urlTmdbResized = 0;
    _urlTmdbSmall = 0;
    _urlOther = 0;
  }

  static void _reportFetch() {
    final sorted = [..._ttfbMs]..sort();
    final avgKb =
        _fetchWithLength == 0 ? 0 : _fetchBytes ~/ _fetchWithLength ~/ 1024;
    logDiag(
      'ImageFetch n=${sorted.length} echecs=$_fetchFailed '
      'ttfbP50=${_pct(sorted, 0.5)}ms ttfbP90=${_pct(sorted, 0.9)}ms '
      'poidsMoyen=${avgKb}Ko poidsTotal=${_fetchBytes ~/ 1024}Ko '
      'simultanesMax=$_inFlightMax',
    );
    _ttfbMs.clear();
    _fetchBytes = 0;
    _fetchWithLength = 0;
    _fetchFailed = 0;
    _inFlightMax = 0;
  }
}

/// Aide pour [OriginBoundImageFileService] : exécute [fetch] en mesurant le
/// délai avant les en-têtes de la réponse.
Future<T> measureImageFetch<T>(
  Future<T> Function() fetch, {
  required int? Function(T response) contentLength,
}) async {
  if (!PosterMetrics.enabled) return fetch();
  final watch = Stopwatch()..start();
  PosterMetrics.fetchStarted();
  try {
    final response = await fetch();
    PosterMetrics.fetchHeaders(watch.elapsedMilliseconds, contentLength(response));
    return response;
  } catch (_) {
    PosterMetrics.fetchFailed();
    rethrow;
  }
}
