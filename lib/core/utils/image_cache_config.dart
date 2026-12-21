import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:orbit_3d_flutter/core/utils/poster_metrics.dart';

/// Clé (donc nom de dossier) du cache disque des images.
const String kOrbitImageCacheKey = 'orbit_image_cache';

/// Taille disque maximale du cache d'images ; au-delà, les fichiers les plus
/// anciens sont supprimés par [OrbitCacheManager.trimToBudget].
const int kOrbitImageCacheBudgetBytes = 300 * 1024 * 1024;

/// Largeur de décodage (pixels) en deçà de laquelle une image TMDB surdimensionnée
/// est demandée en [kThumbnailTmdbWidth].
const int kThumbnailMaxDecodeWidth = 640;

/// Largeur TMDB (`w500`) utilisée pour les vignettes d'affiches.
const int kThumbnailTmdbWidth = 500;

/// Largeur de décodage (pixels) en deçà de laquelle le téléchargement passe de
/// `w500` à `w342` : une tuile TV décode 320 px, `w342` pèse ≈ 40 % de moins.
const int kThumbnailLightMaxDecodeWidth = 342;

/// Largeur TMDB légère, effectivement téléchargée pour ces petits décodages.
const int kThumbnailLightTmdbWidth = 342;

final RegExp _tmdbSizedImage = RegExp(
  r'^(https?://image\.tmdb\.org/t/p/)'
  r'(original|w(\d+)(?:_and_h\d+\w*)?)'
  r'(/[^?#]+)((?:[?#].*)?)$',
);

/// Remplace une taille TMDB surdimensionnée (`original`, `w780`, `w1280`,
/// `w600_and_h900_bestv2`…) par `w500`.
///
/// Les fournisseurs Xtream pointent souvent vers l'original (jusqu'à 2 Mo) alors
/// qu'une tuile TV décode 320 px : l'original gonflait le cache disque et
/// ralentissait chaque premier affichage. TMDB sert toute image dans toute
/// taille, avec le même ratio. Les autres URL et les tailles déjà ≤ `w500`
/// (acteurs `w185`, profils `h632`…) restent inchangées.
String thumbnailImageUrl(String url) {
  final match = _tmdbSizedImage.firstMatch(url);
  if (match == null) return url;
  final width = match.group(2) == 'original' ? null : int.tryParse(match.group(3)!);
  if (width != null && width <= kThumbnailTmdbWidth) return url;
  return '${match.group(1)}w$kThumbnailTmdbWidth${match.group(4)}${match.group(5)}';
}

/// URL effectivement chargée pour une image décodée à [decodeWidth] pixels :
/// la vignette quand le décodage est petit, l'URL d'origine sinon (fonds).
///
/// C'est aussi la **clé de cache** de l'image : elle reste `w500` pour les
/// petits décodages, ce qui conserve les fichiers déjà en cache disque. Le
/// téléchargement lui-même passe par [imageFetchUrlForDecodeWidth].
String imageUrlForDecodeWidth(String url, int? decodeWidth) =>
    decodeWidth != null && decodeWidth <= kThumbnailMaxDecodeWidth
        ? thumbnailImageUrl(url)
        : url;

final RegExp _tmdbThumbnail = RegExp(
  r'^(https?://image\.tmdb\.org/t/p/)w500(/[^?#]+(?:[?#].*)?)$',
);

/// URL téléchargée pour une image décodée à [decodeWidth] pixels : `w342` pour
/// les tuiles TV (≤ [kThumbnailLightMaxDecodeWidth]), sinon la même que
/// [imageUrlForDecodeWidth]. À utiliser avec [imageUrlForDecodeWidth] comme
/// clé de cache, pour que les fichiers `w500` déjà présents restent valables.
String imageFetchUrlForDecodeWidth(String url, int? decodeWidth) {
  final key = imageUrlForDecodeWidth(url, decodeWidth);
  if (decodeWidth == null || decodeWidth > kThumbnailLightMaxDecodeWidth) {
    return key;
  }
  final match = _tmdbThumbnail.firstMatch(key);
  if (match == null) return key;
  return '${match.group(1)}w$kThumbnailLightTmdbWidth${match.group(2)}';
}

/// Supprime les fichiers les plus anciens de [directory] jusqu'à ce que le total
/// passe sous [maxBytes] ; renvoie les octets libérés.
///
/// Les fichiers plus récents que [minAge] (téléchargement possiblement en
/// cours) et les fichiers de base (`.db`, `.json`, `-journal`) sont ignorés.
/// Supprimer un fichier est sûr : `flutter_cache_manager` retire de lui-même
/// l'entrée dont le fichier a disparu.
Future<int> trimDirectoryToBytes(
  Directory directory,
  int maxBytes, {
  Duration minAge = const Duration(minutes: 2),
}) async {
  if (!await directory.exists()) return 0;
  final files = <({File file, int length, DateTime modified})>[];
  var total = 0;
  await for (final entity in directory.list(followLinks: false)) {
    if (entity is! File) continue;
    final name = p.basename(entity.path);
    if (name.endsWith('.db') ||
        name.endsWith('.json') ||
        name.endsWith('-journal')) {
      continue;
    }
    try {
      final stat = await entity.stat();
      files.add((file: entity, length: stat.size, modified: stat.modified));
      total += stat.size;
    } catch (_) {
      // Fichier supprimé entre-temps.
    }
  }
  if (total <= maxBytes) return 0;
  files.sort((a, b) => a.modified.compareTo(b.modified));
  final cutoff = DateTime.now().subtract(minAge);
  var freed = 0;
  for (final entry in files) {
    if (total - freed <= maxBytes || entry.modified.isAfter(cutoff)) break;
    try {
      await entry.file.delete();
      freed += entry.length;
    } catch (_) {
      // Fichier en cours d'utilisation : il sera retenté au prochain passage.
    }
  }
  return freed;
}

/// Follows redirects explicitly so request headers never cross an origin.
class OriginBoundImageFileService extends FileService {
  OriginBoundImageFileService({http.Client? client}) : _providedClient = client;

  final http.Client? _providedClient;
  late final http.Client _client = _providedClient ?? IOClient();
  late final HttpFileService _webService = HttpFileService();

  @override
  Future<FileServiceResponse> get(
    String url, {
    Map<String, String>? headers,
  }) =>
      measureImageFetch<FileServiceResponse>(
        () => _fetch(url, headers: headers),
        contentLength: (response) => response.contentLength,
      );

  Future<FileServiceResponse> _fetch(
    String url, {
    Map<String, String>? headers,
  }) async {
    // Browser networking may follow redirects without exposing intermediate
    // responses. Never pass caller-supplied headers to it.
    if (kIsWeb) return _webService.get(url);

    final initial = Uri.parse(url);
    var current = initial;
    var forwardHeaders = true;
    var redirects = 0;
    while (true) {
      final request = http.Request('GET', current)..followRedirects = false;
      if (forwardHeaders && headers != null) request.headers.addAll(headers);
      final response = await _client.send(request);
      final status = response.statusCode;
      final location = response.headers['location'];
      if (!const {301, 302, 303, 307, 308}.contains(status) ||
          location == null) {
        return HttpGetResponse(response);
      }

      await response.stream.drain<void>();
      final next = current.resolve(location);
      if (++redirects > 5) {
        throw const HttpException('Too many redirects');
      }
      if ((next.scheme != 'http' && next.scheme != 'https') ||
          !next.hasAuthority ||
          next.host.isEmpty ||
          next.userInfo.isNotEmpty) {
        throw const HttpException('Invalid redirect');
      }
      if (next.scheme != initial.scheme ||
          next.host != initial.host ||
          next.port != initial.port) {
        forwardHeaders = false;
      }
      current = next;
    }
  }
}

void configureOrbitImageCache(TargetPlatform platform) {
  if (platform != TargetPlatform.android) return;
  final cache = PaintingBinding.instance.imageCache;
  cache.maximumSize = 200;
  cache.maximumSizeBytes = 80 * 1024 * 1024;
}

/// Cache disque borné des pochettes/stickers (TVmaze/OMDB/TMDB), partagé par
/// toutes les instances [OrbitCachedImage] (y compris les flux en streaming).
///
/// Limite de 8000 objets, TTL de 30 jours et budget de
/// [kOrbitImageCacheBudgetBytes] (voir [trimToBudget]) ; la clé disque
/// `orbit_image_cache` est cohérente avec `snackCacheCleared` (vidage des
/// caches dans les réglages).
///
/// Le cache stocke le fichier tel que reçu : `maxWidthDiskCache` n'est honoré
/// que par `ImageCacheManager`, d'où la réduction à la source via
/// [thumbnailImageUrl].
class OrbitCacheManager extends CacheManager {
  OrbitCacheManager()
      : super(
          Config(
            kOrbitImageCacheKey,
            stalePeriod: const Duration(days: 30),
            maxNrOfCacheObjects: 8000,
            fileService: OriginBoundImageFileService(),
          ),
        );

  /// Ramène le dossier du cache sous [maxBytes] en supprimant les plus anciens
  /// fichiers. Sans effet sur le web ; n'échoue jamais.
  Future<int> trimToBudget({int maxBytes = kOrbitImageCacheBudgetBytes}) async {
    if (kIsWeb) return 0;
    try {
      final base = await getTemporaryDirectory();
      return await trimDirectoryToBytes(
        Directory(p.join(base.path, kOrbitImageCacheKey)),
        maxBytes,
      );
    } catch (e) {
      debugPrint('[OrbitCacheManager] trim ignored: $e');
      return 0;
    }
  }

  /// Instance unique partagée par tous les widgets d'image.
  ///
  /// La classe était instanciée dans le `build()` de chaque
  /// `OrbitCachedImage`/`CachedImage` : sur une grille VOD, chaque frappe au
  /// clavier reconstruisait le parent, donc ~40 `CacheManager` + ~40 `Config`
  /// par frappe. Le cache disque était déjà partagé (même clé
  /// `orbit_image_cache`) ; seule l'instance était dupliquée.
  ///
  /// `CacheManager` est sans état par requête et thread-safe côté API
  /// publique : une instance unique change le comportement du cache, pas celui
  /// des images.
  static final OrbitCacheManager shared = OrbitCacheManager();
}
