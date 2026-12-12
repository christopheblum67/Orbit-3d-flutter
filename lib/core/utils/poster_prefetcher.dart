import 'package:flutter/foundation.dart';
import 'dart:async';
import 'dart:collection';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:orbit_3d_flutter/core/utils/image_cache_config.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';

/// En-têtes de session Cloudflare pour une jaquette hébergée sur l'origine du
/// fournisseur (même logique que `SecureCachedImage`), sinon `null`.
Map<String, String>? posterHeadersFor(WidgetRef ref, String url) {
  try {
    final session = ref.read(cloudflareSessionProvider);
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
  } catch (e) {
    debugPrint('[PosterPrefetcher] ignored error: $e');
  }
  return null;
}

/// Précharge des jaquettes dans le cache disque avec une concurrence bornée.
///
/// Chaque [prefetch] remplace la file précédente : si le focus quitte une
/// catégorie, les téléchargements non démarrés sont abandonnés.
class PosterPrefetcher {
  PosterPrefetcher({this.maxConcurrent = 8});

  final int maxConcurrent;
  final Queue<_Job> _queue = Queue<_Job>();
  int _active = 0;
  int _generation = 0;

  /// Remplace la file par [urls] (les téléchargements en cours se terminent).
  void prefetch(
    Iterable<String> urls, {
    Map<String, String>? Function(String url)? headersFor,
  }) {
    _generation++;
    _queue.clear();
    for (final url in urls) {
      if (url.isEmpty) continue;
      _queue.add(_Job(url, headersFor?.call(url), _generation));
    }
    _pump();
  }

  /// Ajoute [urls] à la file sans abandonner le travail en attente.
  void enqueue(
    Iterable<String> urls, {
    Map<String, String>? Function(String url)? headersFor,
  }) {
    for (final url in urls) {
      if (url.isEmpty) continue;
      _queue.add(_Job(url, headersFor?.call(url), _generation));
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
      final cache = OrbitCacheManager.shared;
      final hit = await cache.getFileFromCache(job.url);
      if (hit == null) {
        await cache.downloadFile(job.url, authHeaders: job.headers);
      }
    } catch (_) {
      // Préchargement opportuniste : une erreur sera retentée à l'affichage.
    } finally {
      _active--;
      _pump();
    }
  }
}

class _Job {
  _Job(this.url, this.headers, this.generation);
  final String url;
  final Map<String, String>? headers;
  final int generation;
}
