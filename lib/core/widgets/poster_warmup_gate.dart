import 'dart:async';

import 'package:flutter/material.dart';
import 'package:orbit_3d_flutter/core/utils/image_cache_config.dart';

/// Retarde l'affichage d'une grille de jaquettes (icône de chargement) le
/// temps de mettre en cache les premières images, pour qu'elles apparaissent
/// d'un coup au lieu d'arriver une à une.
///
/// Version d'essai : le battement est borné par [maxWait] et n'a lieu qu'une
/// fois par [warmKey] (revenir sur une catégorie déjà vue est immédiat).
class PosterWarmupGate extends StatefulWidget {
  const PosterWarmupGate({
    required this.warmKey,
    required this.urls,
    required this.child,
    this.headersFor,
    this.decodeWidth,
    this.maxWait = const Duration(seconds: 3),
    super.key,
  });

  final String warmKey;
  final List<String> urls;
  final Map<String, String>? Function(String url)? headersFor;

  /// Largeur de décodage des tuiles : détermine la vignette téléchargée.
  final int? decodeWidth;
  final Duration maxWait;
  final Widget child;

  @visibleForTesting
  static void resetForTest() => _warmed.clear();

  static final Set<String> _warmed = <String>{};

  @override
  State<PosterWarmupGate> createState() => _PosterWarmupGateState();
}

class _PosterWarmupGateState extends State<PosterWarmupGate> {
  Timer? _timeout;
  bool _ready = true;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _begin();
  }

  @override
  void didUpdateWidget(PosterWarmupGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.warmKey != widget.warmKey) _begin();
  }

  @override
  void dispose() {
    _timeout?.cancel();
    super.dispose();
  }

  void _begin() {
    _timeout?.cancel();
    final generation = ++_generation;
    final urls = widget.urls.where((u) => u.isNotEmpty).take(18).toList();
    if (PosterWarmupGate._warmed.contains(widget.warmKey) || urls.isEmpty) {
      _ready = true;
      return;
    }
    _ready = false;
    void release() {
      if (!mounted || generation != _generation || _ready) return;
      PosterWarmupGate._warmed.add(widget.warmKey);
      setState(() => _ready = true);
    }

    _timeout = Timer(widget.maxWait, release);
    unawaited(
      Future.wait(urls.map(_warm)).whenComplete(release),
    );
  }

  Future<void> _warm(String url) async {
    try {
      final cache = OrbitCacheManager.shared;
      // Même clé et même URL que `OrbitCachedImage` pour cette largeur de
      // décodage : sans cela l'image serait téléchargée une seconde fois à
      // l'affichage.
      final width = widget.decodeWidth;
      final key = width == null
          ? thumbnailImageUrl(url)
          : imageUrlForDecodeWidth(url, width);
      final fetchUrl =
          width == null ? key : imageFetchUrlForDecodeWidth(url, width);
      if (await cache.getFileFromCache(key) == null) {
        await cache.downloadFile(
          fetchUrl,
          key: key,
          authHeaders: widget.headersFor?.call(url),
        );
      }
    } catch (_) {
      // Préchargement opportuniste : l'erreur sera retentée à l'affichage.
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_ready) return widget.child;
    return const Center(child: CircularProgressIndicator());
  }
}
