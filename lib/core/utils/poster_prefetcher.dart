import 'package:flutter/foundation.dart';
import 'dart:async';
import 'dart:collection';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:orbit_3d_flutter/core/utils/image_cache_config.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/services/cloudflare_session_manager.dart';

/// En-têtes de session Cloudflare pour une jaquette hébergée sur l'origine du
/// fournisseur (même logique que `SecureCachedImage`), sinon `null`.
Map<String, String>? posterHeadersFor(WidgetRef ref, String url) {
  try {
    return posterHeadersForSession(ref.read(cloudflareSessionProvider), url);
  } catch (e) {
    debugPrint('[PosterPrefetcher] ignored error: $e');
  }
  return null;
}

/// Variante sans `WidgetRef`, pour les tâches qui survivent à leur écran.
Map<String, String>? posterHeadersForSession(
  CloudflareSessionManager session,
  String url,
) {
  final a = Uri.tryParse(url);
  final b = Uri.tryParse(session.baseUrl);
  if (a != null &&
      b != null &&
      a.hasAuthority &&
      b.hasAuthority &&
      a.userInfo.isEmpty &&
      b.userInfo.isEmpty &&
      a.scheme == b.scheme &&
      a.host == b.host &&
      a.port == b.port) {
    return session.videoHeaders;
  }
  return null;
}

/// Précharge des jaquettes dans le cache disque avec une concurrence bornée.
///
/// Chaque [prefetch] remplace la file précédente : si le focus quitte une
/// catégorie, les téléchargements non démarrés sont abandonnés.
///
/// Les URL TMDB surdimensionnées sont ramenées à la même vignette que celle
/// chargée par `OrbitCachedImage` ([imageUrlForDecodeWidth] pour la clé de
/// cache, [imageFetchUrlForDecodeWidth] pour le téléchargement) : sans cela, la
/// clé du cache différerait et le préchargement serait inutile. [decodeWidth]
/// est la largeur de décodage des tuiles, la même que celle de la grille.
class PosterPrefetcher {
  PosterPrefetcher({
    this.maxConcurrent = 8,
    @visibleForTesting
    Future<void> Function(String url, Map<String, String>? headers, String key)?
        fetch,
  }) : _fetch = fetch ?? _fetchToDiskCache;

  final int maxConcurrent;
  final Future<void> Function(
    String url,
    Map<String, String>? headers,
    String key,
  ) _fetch;
  final Queue<_Job> _queue = Queue<_Job>();
  int _active = 0;
  int _generation = 0;

  static Future<void> _fetchToDiskCache(
    String url,
    Map<String, String>? headers,
    String key,
  ) async {
    final cache = OrbitCacheManager.shared;
    if (await cache.getFileFromCache(key) == null) {
      await cache.downloadFile(url, key: key, authHeaders: headers);
    }
  }

  /// Remplace la file par [urls] (les téléchargements en cours se terminent).
  void prefetch(
    Iterable<String> urls, {
    Map<String, String>? Function(String url)? headersFor,
    int? decodeWidth,
  }) {
    _generation++;
    _queue.clear();
    _add(urls, headersFor, decodeWidth);
  }

  /// Ajoute [urls] à la file sans abandonner le travail en attente.
  void enqueue(
    Iterable<String> urls, {
    Map<String, String>? Function(String url)? headersFor,
    int? decodeWidth,
  }) =>
      _add(urls, headersFor, decodeWidth);

  void _add(
    Iterable<String> urls,
    Map<String, String>? Function(String url)? headersFor,
    int? decodeWidth,
  ) {
    for (final url in urls) {
      if (url.isEmpty) continue;
      // Clé ET URL téléchargée = celles que calcule `OrbitCachedImage` pour ce
      // décodage ([imageUrlForDecodeWidth] / [imageFetchUrlForDecodeWidth]) :
      // une clé différente ferait télécharger la même jaquette deux fois (une
      // fois ici, une fois à l'affichage). Sans largeur connue, on garde la
      // vignette `w500`.
      final key = decodeWidth == null
          ? thumbnailImageUrl(url)
          : imageUrlForDecodeWidth(url, decodeWidth);
      _queue.add(
        _Job(
          decodeWidth == null
              ? key
              : imageFetchUrlForDecodeWidth(url, decodeWidth),
          key,
          headersFor?.call(url),
          _generation,
        ),
      );
    }
    _pump();
  }

  void cancel() {
    _generation++;
    _queue.clear();
  }

  void _pump() {
    while (_active < maxConcurrent && _queue.isNotEmpty) {
      final job = _queue.removeFirst();
      if (job.generation != _generation) continue;
      _active++;
      unawaited(_run(job));
    }
  }

  Future<void> _run(_Job job) async {
    try {
      await _fetch(job.url, job.headers, job.key);
    } catch (_) {
      // Préchargement opportuniste : une erreur sera retentée à l'affichage.
    } finally {
      _active--;
      _pump();
    }
  }
}

class _Job {
  _Job(this.url, this.key, this.headers, this.generation);
  final String url;
  final String key;
  final Map<String, String>? headers;
  final int generation;
}
