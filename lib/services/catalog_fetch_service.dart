import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:orbit_3d_flutter/core/utils/app_log.dart';
import 'package:orbit_3d_flutter/core/utils/catalog_diagnostic.dart';
import 'package:orbit_3d_flutter/services/catalog_disk_cache.dart';
import 'package:orbit_3d_flutter/services/catalog_http_validators.dart';
import 'package:orbit_3d_flutter/services/stream_helpers.dart'
    show StreamNetworkException;

typedef CatalogHttpGet = Future<Response<dynamic>> Function(
  String url, {
  Options? options,
});

class CatalogFetchService {
  CatalogFetchService({
    required CatalogDiskCache cache,
    required CatalogHttpValidators validators,
    required CatalogHttpGet get,
  })  : _cache = cache,
        _validators = validators,
        _get = get;

  final CatalogDiskCache _cache;
  final CatalogHttpValidators _validators;
  final CatalogHttpGet _get;
  final Set<String> _revalidating = {};
  Completer<void>? _mediaProcessing;
  Future<void> _revalidationTail = Future<void>.value();

  /// Serializes large media processing with background cache revalidation.
  Future<void Function()> beginMediaProcessing() async {
    while (true) {
      final tail = _revalidationTail;
      await tail;
      if (!identical(tail, _revalidationTail)) continue;
      final active = _mediaProcessing;
      if (active != null) {
        await active.future;
        continue;
      }
      final completion = Completer<void>();
      _mediaProcessing = completion;
      return () {
        if (identical(_mediaProcessing, completion)) {
          _mediaProcessing = null;
          completion.complete();
        }
      };
    }
  }

  Future<void> waitForRevalidations() async {
    while (true) {
      final tail = _revalidationTail;
      await tail;
      if (identical(tail, _revalidationTail)) return;
    }
  }

  void _queueRevalidation(String name, String cacheKey, String url) {
    final id = '$name|$cacheKey';
    if (!_revalidating.add(id)) return;
    _revalidationTail = _revalidationTail.then((_) async {
      try {
        while (_mediaProcessing != null) {
          await _mediaProcessing!.future;
        }
        await fetch(name, cacheKey, url, useFreshCache: false);
      } catch (error) {
        logDiag('Catalogue $name: revalidation failed: ${error.runtimeType}');
      } finally {
        _revalidating.remove(id);
      }
    });
  }

  static const Duration maxStaleAge = Duration(days: 7);

  Future<Uint8List> fetch(
    String name,
    String cacheKey,
    String url, {
    bool useFreshCache = true,
  }) async {
    if (useFreshCache) {
      final cached = await traceCatalogStep(
        name,
        'cache_read',
        () => _cache.read(name, cacheKey),
      );
      if (cached != null && cached.isNotEmpty) {
        logDiag('Catalogue $name: cache disque (${cached.length} o)');
        return cached;
      }
      // Stale-while-revalidate : un catalogue périmé mais récent est servi
      // tout de suite, la mise à jour réseau se fait en arrière-plan et sera
      // utilisée au prochain démarrage.
      final old = await _cache.read(name, cacheKey, maxAgeLimit: maxStaleAge);
      if (old != null && old.isNotEmpty) {
        logDiag('Catalogue $name: cache périmé servi (${old.length} o), '
            'revalidation en arrière-plan');
        _queueRevalidation(name, cacheKey, url);
        return old;
      }
    }
    final stale = await _cache.read(
      name,
      cacheKey,
      maxAgeLimit: const Duration(days: 365000),
    );
    final headers = await _validators.headers(url, stale);
    Future<Response<dynamic>> request(Map<String, String> headers) =>
        traceCatalogStep(
          name,
          'network',
          () => _get(
            url,
            options: Options(
              headers: headers,
              responseType: ResponseType.bytes,
              validateStatus: (status) =>
                  status != null &&
                  (status == 304 || (status >= 200 && status < 300)),
            ),
          ),
        );
    var response = await request(headers);
    bool cannotStore(Response<dynamic> response) =>
        (response.headers.value('cache-control') ?? '')
            .toLowerCase()
            .split(',')
            .any((part) => part.trim() == 'no-store') ||
        (varyBlocksCaching(response.headers.value('vary')));
    if (response.statusCode == 304) {
      if (headers.isNotEmpty && stale != null) {
        if (cannotStore(response)) {
          await _cache.remove(name, cacheKey);
          await _validators.save(url, stale, cacheControl: 'no-store');
        } else {
          await _cache.write(name, cacheKey, stale);
        }
        return stale;
      }
      response = await request(const {});
    }
    if (response.statusCode != 200) {
      throw StreamNetworkException('Réponse $name invalide.');
    }
    final data = response.data;
    final bytes = data is Uint8List
        ? data
        : Uint8List.fromList(data is List<int> ? data : const <int>[]);
    if (bytes.isEmpty) {
      throw StreamNetworkException('Réponse $name vide.');
    }
    if (cannotStore(response)) {
      logDiag('Catalogue $name: cache disque refusé '
          'cache-control=${response.headers.value('cache-control')} '
          'vary=${response.headers.value('vary')}');
      await _cache.remove(name, cacheKey);
    } else {
      await traceCatalogStep(
        name,
        'cache_write',
        () => _cache.write(name, cacheKey, bytes),
      );
    }
    await _validators.save(
      url,
      bytes,
      etag: response.headers.value('etag'),
      lastModified: response.headers.value('last-modified'),
      cacheControl: response.headers.value('cache-control'),
      vary: response.headers.value('vary'),
    );
    return bytes;
  }
}
