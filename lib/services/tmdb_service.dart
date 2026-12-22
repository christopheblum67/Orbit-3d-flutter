import 'dart:async';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:hive/hive.dart';
import 'package:meta/meta.dart';
import 'package:orbit_3d_flutter/core/utils/app_log.dart';
import 'package:orbit_3d_flutter/core/utils/json_retyping.dart';
import 'package:orbit_3d_flutter/core/utils/logger_service.dart';
import 'package:orbit_3d_flutter/core/utils/safe_async.dart';
import 'package:orbit_3d_flutter/models/cast.dart';
import 'package:orbit_3d_flutter/models/movie_detail.dart';
import 'package:orbit_3d_flutter/models/person.dart';
import 'package:orbit_3d_flutter/models/series_detail.dart';
import 'package:orbit_3d_flutter/models/tmdb_rank_entry.dart';
import 'package:orbit_3d_flutter/services/tmdb_api_key_store.dart';

/// Client TMDB (TheMovieDB) avec rate limiting, cache Hive et gestion d'erreurs
class TmdbService {
  static const String _baseUrl = 'https://api.themoviedb.org/3';
  static const String _imageBaseUrl = 'https://image.tmdb.org/t/p';
  static const String _cacheBoxName = 'metadata_cache';
  static const Duration _cacheTtl = Duration(hours: 24);

  /// Les entrées « light » (genres, affiche, note) bougent peu : durée longue
  /// pour que le matchmaking conserve ses données d'une session à l'autre.
  static const Duration _lightCacheTtl = Duration(days: 30);

  /// Un titre introuvable sur TMDB est réessayé après une semaine seulement :
  /// les titres de panel IPTV sans équivalent sont la règle, pas l'exception.
  static const Duration _negativeLightCacheTtl = Duration(days: 7);
  static const int _maxRequestsPer10Seconds = 40;

  final Dio _dio;
  final LoggerService _logger = LoggerService.instance;
  Box? _cacheBox;
  final _requestTimestamps = <int>[];

  /// Résout la clé API à injecter dans chaque requête.
  ///
  /// Permet d'instancier un [TmdbService] **dédié** avec une autre clé (ex. la
  /// clé d'affinité) tout en gardant le reste de l'app sur la clé effective.
  final String Function() _keyResolver;

  static String _defaultKeyResolver() => TmdbApiKeyStore.instance.effectiveKey;

  TmdbService({String Function()? keyResolver, @visibleForTesting Dio? dio})
      : _keyResolver = keyResolver ?? _defaultKeyResolver,
        _dio = dio ??
            Dio(
          BaseOptions(
            baseUrl: _baseUrl,
            connectTimeout: const Duration(seconds: 10),
            receiveTimeout: const Duration(seconds: 20),
            // TMDB renvoie du JSON : sans `responseType` explicite, Dio peut
            // livrer un `Map<dynamic, dynamic>` et le cast
            // `as Map<String, dynamic>` des parseurs échoue
            // (type '_Map<dynamic, dynamic>' is not a subtype of
            // 'Map<String, dynamic>'), ce qui faisait planter la fiche d'un
            // film téléchargé / en cache.
            responseType: ResponseType.json,
            queryParameters: {
              'language': 'fr-FR',
            },
          ),
        ) {
    _initCache();
    // La clé API est injectée à la volée : **uniquement l'override utilisateur**
    /// (Réglages → Contenu → Clé API TMDB). Pas de clé de build partagée.
    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.extra['tmdb_validate'] == true) {
            return handler.next(options);
          }
          final key = _keyResolver();
          if (key.startsWith('eyJ')) {
            // Jeton d'accès v4 (« Read Access Token ») : en-tête Bearer.
            options.headers['Authorization'] = 'Bearer $key';
            options.queryParameters.remove('api_key');
          } else if (key.isNotEmpty) {
            options.queryParameters['api_key'] = key;
          } else {
            options.queryParameters.remove('api_key');
          }
          handler.next(options);
        },
      ),
    );
    _dio.interceptors.add(
      LogInterceptor(
        requestBody: false,
        responseBody: false,
        requestHeader: false,
        responseHeader: false,
        logPrint: (msg) => _logger.debug('[TMDB] ${_maskSensitive(msg)}'),
      ),
    );
  }

  /// Masque les valeurs sensibles (clés API) avant journalisation.
  String _maskSensitive(Object msg) {
    final masked = msg.toString().replaceAll(
          RegExp(r'api_key=[^&\s]+'),
          'api_key=***',
        );
    return masked;
  }

  Future<void> _initCache() async {
    if (!Hive.isBoxOpen(_cacheBoxName)) {
      // Mesure de diagnostic : l'ouverture d'une boîte Hive non paresseuse lit
      // et analyse tout le fichier dans l'isolat de l'interface.
      final watch = Stopwatch()..start();
      _cacheBox = await Hive.openBox(_cacheBoxName);
      final path = _cacheBox!.path;
      var bytes = -1;
      try {
        if (path != null) bytes = File(path).lengthSync();
      } catch (_) {}
      logDiag(
        'HIVE open $_cacheBoxName ms=${watch.elapsedMilliseconds} '
        'entries=${_cacheBox!.length} bytes=$bytes',
      );
    } else {
      _cacheBox = Hive.box(_cacheBoxName);
    }
  }

  bool get hasApiKey => _keyResolver().isNotEmpty;

  /// Vérifie qu'une clé est valide via l'endpoint `/configuration`.
  Future<bool> validateApiKey(String key) async {
    final candidate = key.trim();
    if (candidate.isEmpty) return false;
    final result = await safeAsync<bool>(
      () async {
        final response = await _dio.get(
          '/configuration',
          // On désactive l'injection de la clé effective (extra `tmdb_validate`)
          // pour tester précisément la clé saisie.
          queryParameters: {
            if (!candidate.startsWith('eyJ')) 'api_key': candidate,
          },
          options: Options(
            extra: const {'tmdb_validate': true},
            headers: candidate.startsWith('eyJ')
                ? {'Authorization': 'Bearer $candidate'}
                : null,
          ),
        );
        return response.statusCode == 200;
      },
      context: 'TmdbService.validateApiKey',
      fallbackValue: false,
    );
    return result.getOrElse(false);
  }

  /// Rate limiter : max 40 req/10s (token bucket simple)
  Future<void> _waitForRateLimit() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    _requestTimestamps.removeWhere((ts) => now - ts > 10000);

    if (_requestTimestamps.length >= _maxRequestsPer10Seconds) {
      final oldest = _requestTimestamps.first;
      final waitMs = 10000 - (now - oldest);
      if (waitMs > 0) {
        await Future.delayed(Duration(milliseconds: waitMs));
      }
    }
    _requestTimestamps.add(DateTime.now().millisecondsSinceEpoch);
  }

  /// Récupère depuis le cache si valide
  T? _getCached<T>(
    String key,
    T Function(Map<String, dynamic>) fromJson, {
    Duration? ttl,
  }) {
    if (_cacheBox == null) return null;
    final entry = _cacheBox!.get(key);
    if (entry == null) return null;

    final Map<String, dynamic> data = Map<String, dynamic>.from(entry);
    final fetchedAt = data['fetchedAt'] as int? ?? 0;
    if (DateTime.now().millisecondsSinceEpoch - fetchedAt >
        (ttl ?? _cacheTtl).inMilliseconds) {
      _cacheBox!.delete(key);
      return null;
    }
    final raw = data['data'];
    // Un cache "vide" est codé par un container vide : on le traite comme
    // un non-résultat pour ne pas stocker d'objets nuls.
    if (raw == null) return null;
    // `Map<String, dynamic>.from` ne retype que la RACINE : les maps
    // imbriquées relues de Hive restent des `_Map<dynamic, dynamic>` et font
    // échouer les cast des parseurs. Même défaut que le cache TVmaze.
    final values = deepRetypeMap(raw as Map);
    if (values.isEmpty) return null;
    return fromJson(values);
  }

  /// Vrai si [key] porte un « non-résultat » encore frais.
  ///
  /// [_getCached] renvoie `null` pour une entrée vide, comme pour une entrée
  /// absente : sans ce test, le cache négatif n'avait aucun effet et chaque
  /// ouverture de grille relançait la recherche réseau des titres introuvables.
  bool _hasFreshEmpty(String key, Duration ttl) {
    final entry = _cacheBox?.get(key);
    if (entry == null) return false;
    final data = Map<String, dynamic>.from(entry as Map);
    final fetchedAt = data['fetchedAt'] as int? ?? 0;
    if (DateTime.now().millisecondsSinceEpoch - fetchedAt >
        ttl.inMilliseconds) {
      return false;
    }
    final raw = data['data'];
    return raw is Map && raw.isEmpty;
  }

  static int _lightHits = 0;
  static int _lightNegativeHits = 0;
  static int _lightMisses = 0;
  static int _lightNormalizeMicros = 0;

  static void _logLightStats() {
    if (_lightMisses % 12 != 0) return;
    logDiag(
      'TMDBLIGHT hits=$_lightHits negatifs=$_lightNegativeHits '
      'reseau=$_lightMisses normalisation=${_lightNormalizeMicros ~/ 1000}ms',
    );
  }

  /// Sauvegarde dans le cache
  Future<void> _setCache(String key, Map<String, dynamic> data) async {
    if (_cacheBox == null) return;
    await _cacheBox!.put(key, {
      'data': data,
      'fetchedAt': DateTime.now().millisecondsSinceEpoch,
    });
  }

  // ==================== FILMS ====================

  /// Nettoie un titre de panel IPTV avant recherche TMDB.
  /// Les panels ajoutent souvent des tags qualité (« FRENCH 1080p », « CAM »,
  /// « WEB-DL », année entre parenthèses…) qui font échouer la recherche.
  static String normalizeSearchTitle(String title) {
    var t = title.trim();
    if (t.isEmpty) return t;

    // Certains panels écrivent « [FR[ » au lieu de « [FR] ».
    t = t.replaceFirst(_frPrefixPattern, ' ');

    // Retire les segments entre parenthèses/crochets/accolades : (2009), [4K],
    // {FRENCH}, (VOSTFR)…
    t = t.replaceAll(_bracketedPattern, ' ');

    // Retire une année seule (19xx/20xx) qui n'est pas dans le titre.
    t = t.replaceAll(_yearPattern, ' ');

    // Retire les tags qualité/source courants (mots entiers).
    const tags = [
      'cam',
      'ts',
      'hdts',
      'telesync',
      'screener',
      'telecine',
      'bdscr',
      'hdcam',
      'hq',
      'proper',
      'repack',
      'remux',
      '10bit',
      '8bit',
      'hdr',
      'hdr10',
      'dolby',
      'atmos',
      'dts',
      'x264',
      'x265',
      'h264',
      'h265',
      'avc',
      'hevc',
      'xvid',
      'divx',
      'mpeg',
      'av1',
      'hdr10plus',
      'hlg',
      'dv',
      'webrip',
      'web-dl',
      'webdl',
      'bluray',
      'blu-ray',
      'brrip',
      'bdrip',
      'dvdrip',
      'hdtv',
      'dvd',
      'pcrip',
      'dvdr',
      'microhd',
      'hd',
      'fhd',
      'uhd',
      '4k',
      '8k',
      '2160p',
      '1080p',
      '720p',
      '480p',
      '360p',
      '240p',
      'french',
      'vf',
      'vff',
      'vo',
      'vost',
      'vostfr',
      'subfrench',
      'multi',
      'multilingual',
      'trudub',
      'truetheatre',
      'subtitled',
      'subbed',
      'sous-titres',
      'fr',
      'en',
      'pixel',
      'yts',
      'roarbxt',
      'german',
      'spanish',
      'italian',
      'aac',
      'ac3',
      'mp3',
      'flac',
      'eac3',
      'qaa',
      'aafrfs',
      'cc',
      'imax',
      'imax3d',
    ];
    // Compilé une seule fois : reconstruire ce motif (plus de cent
    // alternatives) à chaque appel coûtait cher, et la grille VOD en lance une
    // quarantaine d'un coup à l'ouverture de l'écran.
    final tagPattern = _tagPatternCache ??= RegExp(
      '\\b(?:${tags.join('|')})\\b',
      caseSensitive: false,
    );
    t = t.replaceAll(tagPattern, ' ');

    // Filtre les artefacts types « - » ou « . » : Netflix suit ce format pour
    // les saisons déjà enrichies ; nettoie aussi les double espaces.
    t = t.replaceAll(_separatorsPattern, ' ');
    t = t.replaceAll(_spacesPattern, ' ').trim();
    t = t.replaceAll(_edgePunctuationPattern, '');

    return t;
  }

  static RegExp? _tagPatternCache;
  static final RegExp _frPrefixPattern =
      RegExp(r'^\[\s*FR\s*\[', caseSensitive: false);
  static final RegExp _bracketedPattern = RegExp(r'[\(\[{][^)\]}]*[\)\]}]');
  static final RegExp _yearPattern = RegExp(r'\b(?:19|20)\d{2}\b');
  static final RegExp _separatorsPattern = RegExp(r'[-_.]+');
  static final RegExp _spacesPattern = RegExp(r'\s+');
  static final RegExp _edgePunctuationPattern =
      RegExp(r'^[\s,;:]+|[\s,;:]+$');

  /// Recherche un film par titre + année (pour mapper Xtream ID → TMDB ID)
  Future<int?> searchMovieId(
    String title, {
    int? year,
    String? language,
  }) async {
    if (!hasApiKey) return null;
    await _waitForRateLimit();

    final result = await safeAsync<int?>(
      () async {
        final queryParams = <String, String>{
          'query': normalizeSearchTitle(title),
          'include_adult': 'false',
        };
        if (language != null) queryParams['language'] = language;
        if (year != null && year > 0) {
          queryParams['year'] = year.toString();
        }

        final response =
            await _dio.get('/search/movie', queryParameters: queryParams);
        final results = response.data['results'] as List?;
        if (results != null && results.isNotEmpty) {
          // Prendre le premier résultat (le plus pertinent)
          return results.first['id'] as int;
        }
        return null;
      },
      context: 'TmdbService.searchMovieId',
      fallbackValue: null,
    );
    return result.valueOrNull;
  }

  /// Recherche légère d'un film : renvoie directement une entrée de classement
  /// (poster, note, année, genres, synopsis, votes) à partir du 1er résultat.
  /// Une seule requête par film, mise en cache Hive (même TTL 24h).
  /// Utilisée pour pré-enrichir les cartes de la grille VOD en arrière-plan.
  Future<TmdbRankEntry?> searchMovieLight(String title, {int? year}) async {
    return _searchMovieLight(title, year: year, verified: false);
  }

  Future<TmdbRankEntry?> searchMovieLightVerified(String title, int year) =>
      _searchMovieLight(title, year: year, verified: true);

  Future<TmdbRankEntry?> _searchMovieLight(
    String title, {
    int? year,
    required bool verified,
  }) async {
    if (!hasApiKey) return null;

    final cacheKey = _cacheKey('grid', title, year ?? 0);
    final cached = _getCached(
      cacheKey,
      (d) => TmdbRankEntry.fromMovieJson(d),
      ttl: _lightCacheTtl,
    );
    if (cached != null) {
      _lightHits++;
      return !verified || _matchesLightIdentity(cached, title, year)
          ? cached
          : null;
    }
    // Titre déjà cherché sans résultat : inutile de relancer le réseau.
    if (_hasFreshEmpty(cacheKey, _negativeLightCacheTtl)) {
      _lightNegativeHits++;
      return null;
    }

    _lightMisses++;
    // Les recherches de toute une grille reprennent dans la même file de
    // micro-tâches : sans cette pause, elles s'enchaînent sans laisser l'écran
    // se redessiner.
    await Future<void>.delayed(Duration.zero);
    await _waitForRateLimit();

    final result = await safeAsync<TmdbRankEntry?>(
      () async {
        final normalizeWatch = Stopwatch()..start();
        final query = normalizeSearchTitle(title);
        _lightNormalizeMicros += normalizeWatch.elapsedMicroseconds;
        _logLightStats();
        final queryParams = <String, String>{
          'query': query,
          'include_adult': 'false',
        };
        if (year != null && year > 0) {
          queryParams['year'] = year.toString();
        }
        final response =
            await _dio.get('/search/movie', queryParameters: queryParams);
        final results = response.data['results'] as List?;
        if (results == null || results.isEmpty) {
          // Cache un résultat "vide" pour éviter de re-chercher sans cesse.
          await _setCache(cacheKey, const <String, dynamic>{});
          return null;
        }
        final raw = verified
            ? selectVerifiedLightResult(results, title, year, isTv: false)
            : Map<String, dynamic>.from(results.first as Map);
        if (raw == null) return null;
        final entry = TmdbRankEntry.fromMovieJson(raw);
        await _setCache(
          cacheKey,
          raw,
        );
        return entry;
      },
      context: 'TmdbService.searchMovieLight',
      fallbackValue: null,
    );
    return result.valueOrNull;
  }

  static bool _matchesLightIdentity(TmdbRankEntry entry, String title, int? year) {
    final normalized = normalizeSearchTitle(title).toLowerCase();
    return normalized.isNotEmpty &&
        year != null &&
        year > 0 &&
        entry.year == year &&
        entry.tmdbId > 0 &&
        normalizeSearchTitle(entry.title).toLowerCase() == normalized;
  }

  @visibleForTesting
  static Map<String, dynamic>? selectVerifiedLightResult(
    List<dynamic> results,
    String title,
    int? year, {
    required bool isTv,
  }) {
    final matches = <int, Map<String, dynamic>>{};
    for (final result in results) {
      final raw = Map<String, dynamic>.from(result as Map);
      final entry = isTv
          ? TmdbRankEntry.fromTvJson(raw)
          : TmdbRankEntry.fromMovieJson(raw);
      if (_matchesLightIdentity(entry, title, year)) matches[entry.tmdbId] = raw;
    }
    return matches.length == 1 ? matches.values.single : null;
  }

  String _cacheKey(String prefix, String id, [int? suffix]) =>
      suffix != null ? 'tmdb:$prefix:$id:$suffix' : 'tmdb:$prefix:$id';

  /// Lecture **cache seul** (aucun réseau, aucune attente) de l'entrée
  /// `searchMovieLight` d'un film.
  ///
  /// L'onglet Matchmaking (« Pour vous ») parcourt tout le catalogue : il ne peut
  /// pas résoudre le genre TMDB de 100 000 films (rate-limit TMDB). Il réutilise
  /// donc, sans latence, les genres réels **déjà résolus** par les tuiles et
  /// l'enrichissement de grille — mêmes clés de cache Hive partagées. Renvoie
  /// `null` si l'entrée est absente ou expirée (aucune requête déclenchée).
  TmdbRankEntry? peekMovieLight(String title, {int? year}) {
    if (!hasApiKey) return null;
    return _getCached(
      _cacheKey('grid', title, year ?? 0),
      (d) => TmdbRankEntry.fromMovieJson(d),
      ttl: _lightCacheTtl,
    );
  }

  /// Idem [peekMovieLight], côté séries (`searchTvLight`).
  TmdbRankEntry? peekTvLight(String title, {int? year}) {
    if (!hasApiKey) return null;
    return _getCached(
      _cacheKey('gridTv', title, year ?? 0),
      (d) => TmdbRankEntry.fromTvJson(d),
      ttl: _lightCacheTtl,
    );
  }

  /// Détails complets d'un film
  Future<MovieDetail?> getMovieDetail(
    int tmdbId, {
    String? language,
  }) async {
    if (!hasApiKey) return null;

    final cacheKey = _cacheKey(
      'movie',
      language == null ? tmdbId.toString() : '$tmdbId:$language',
    );
    final cached = _getCached(cacheKey, (d) => _parseMovieDetail(d, tmdbId));
    if (cached != null) return cached;

    await _waitForRateLimit();

    final result = await safeAsync<MovieDetail?>(
      () async {
        // Paralléliser detail + credits + images + videos + external_ids
        final futures = await Future.wait(
          [
            _dio.get(
              '/movie/$tmdbId',
              queryParameters: {
                'append_to_response':
                    'credits,images,videos,external_ids,keywords,release_dates',
                if (language != null) 'language': language,
              },
            ),
          ],
          eagerError: false,
        );

        final detailResponse = futures[0];
        if (detailResponse.data == null) return null;

        final detail = _parseMovieDetail(detailResponse.data, tmdbId);
        await _setCache(cacheKey, detailResponse.data);
        return detail;
      },
      context: 'TmdbService.getMovieDetail',
      fallbackValue: null,
    );
    return result.valueOrNull;
  }

  MovieDetail _parseMovieDetail(Map<String, dynamic> data, int tmdbId) {
    final externalIds = data['external_ids'] as Map<String, dynamic>? ?? {};
    final imdbId = externalIds['imdb_id'] as String? ?? '';
    final tvmazeId = externalIds['tvmaze_id'] as int? ?? 0;

    final credits = data['credits'] as Map<String, dynamic>? ?? {};
    final castList = (credits['cast'] as List<dynamic>? ?? [])
        .map((e) => _parseActor(e, ActorSource.tmdb))
        .toList();
    final crewList = (credits['crew'] as List<dynamic>? ?? [])
        .map((e) => CrewMember.fromMap(e))
        .toList();

    final images = data['images'] as Map<String, dynamic>? ?? {};
    final backdrops = (images['backdrops'] as List<dynamic>? ?? [])
        .where((b) => b['file_path'] != null)
        .toList();
    final backdropUrl = backdrops.isNotEmpty
        ? '$_imageBaseUrl/w1280${backdrops.first['file_path']}'
        : null;

    final videos = data['videos'] as Map<String, dynamic>? ?? {};
    final results = videos['results'] as List<dynamic>? ?? [];
    String? trailerUrl;
    for (final video in results) {
      if (video['site'] == 'YouTube' &&
          video['type'] == 'Trailer' &&
          video['key'] != null) {
        trailerUrl = 'https://www.youtube.com/watch?v=${video['key']}';
        break;
      }
    }

    final keywordsData = data['keywords'] as Map<String, dynamic>? ?? {};
    final keywords = (keywordsData['keywords'] as List<dynamic>? ?? [])
        .map((k) => k['name'] as String)
        .toList();

    final genres = (data['genres'] as List<dynamic>? ?? [])
        .map((g) => g['name'] as String)
        .join(', ');

    final originCountry = (data['origin_country'] as List<dynamic>? ?? [])
        .map((c) => c.toString())
        .toList();

    final spokenLanguages = (data['spoken_languages'] as List<dynamic>? ?? [])
        .map((l) => l['english_name'] as String)
        .toList();

    final productionCompanies =
        (data['production_companies'] as List<dynamic>? ?? [])
            .map((p) => p['name'] as String)
            .toList();

    return MovieDetail(
      id: data['id'].toString(),
      title: data['title'] ?? '',
      description: data['overview'] ?? '',
      posterUrl: data['poster_path'] != null
          ? '$_imageBaseUrl/w500${data['poster_path']}'
          : '',
      year: _parseYear(data['release_date']),
      genre: genres,
      director: _extractDirector(crewList),
      rating: (data['vote_average'] as num?)?.toDouble() ?? 0,
      pegi: _parseCertification(data),
      streamId: '', // Sera rempli par Xtream
      tmdbId: tmdbId,
      imdbId: imdbId,
      tvmazeId: tvmazeId,
      runtime: data['runtime'] as int? ?? 0,
      keywords: keywords,
      originCountry: originCountry,
      spokenLanguages: spokenLanguages,
      budget: data['budget'] as int? ?? 0,
      revenue: data['revenue'] as int? ?? 0,
      status: data['status'] ?? '',
      tagline: data['tagline'] as String?,
      voteCount: data['vote_count'] as int? ?? 0,
      productionCompanies: productionCompanies,
      certification: _parseCertification(data),
      trailerUrl: trailerUrl,
      backdropUrl: backdropUrl,
      originalLanguage: data['original_language'],
      originalTitle: data['original_title'],
      cast: castList,
      crew: crewList,
      dataSource: 'tmdb',
    );
  }

  // ==================== PERSONNES (TMDB People) ====================

  /// Recherche une personne par nom, renvoie son ID TMDB (0 si introuvable)
  Future<int?> searchPerson(String name) async {
    if (!hasApiKey) return null;
    await _waitForRateLimit();

    final result = await safeAsync<int?>(
      () async {
        final response = await _dio.get(
          '/search/person',
          queryParameters: {
            'query': name,
            'include_adult': 'false',
          },
        );
        final results = response.data['results'] as List?;
        if (results != null && results.isNotEmpty) {
          return results.first['id'] as int;
        }
        return null;
      },
      context: 'TmdbService.searchPerson',
      fallbackValue: null,
    );
    return result.valueOrNull;
  }

  /// Détail complet d'une personne TMDB (bio + filmographie)
  Future<PersonDetail?> getPersonDetail(int personId) async {
    if (!hasApiKey) return null;

    final cacheKey = _cacheKey('person_combined', personId.toString());
    final cached = _getCached(cacheKey, (d) {
      final person = d['person'] as Map<String, dynamic>? ?? {};
      final credits = d['credits'] as Map<String, dynamic>?;
      return PersonDetail.fromTmdbJson(person, creditsJson: credits);
    });
    if (cached != null) return cached;

    await _waitForRateLimit();
    final result = await safeAsync<PersonDetail?>(
      () async {
        final detailResponse = await _dio.get('/person/$personId');
        if (detailResponse.data == null) return null;
        final creditsResponse =
            await _dio.get('/person/$personId/combined_credits');
        final credits = creditsResponse.data as Map<String, dynamic>? ??
            const <String, dynamic>{};
        final detail = PersonDetail.fromTmdbJson(
          detailResponse.data,
          creditsJson: creditsResponse.data,
        );
        await _setCache(cacheKey, {
          'person': detailResponse.data,
          'credits': credits,
        });
        return detail;
      },
      context: 'TmdbService.getPersonDetail',
      fallbackValue: null,
    );
    return result.valueOrNull;
  }

  /// Filmographie connue d'une personne (titre, année, note, affiche)
  Future<List<TmdbRankEntry>> getPersonKnownFor(int personId) async {
    final person = await getPersonDetail(personId);
    if (person == null) return const <TmdbRankEntry>[];
    return person.knownFor
        .map(
          (c) => TmdbRankEntry(
            tmdbId: c.tmdbId,
            title: c.title,
            posterPath: c.posterPath,
            year: c.year,
            rating: c.voteAverage,
            isTv: c.isTv,
          ),
        )
        .toList();
  }

  // ==================== SÉRIES (TMDB TV) ====================

  /// Recherche une série par titre + année
  Future<int?> searchTvId(
    String title, {
    int? year,
    String? language,
  }) async {
    if (!hasApiKey) return null;
    await _waitForRateLimit();

    final result = await safeAsync<int?>(
      () async {
        final queryParams = <String, String>{
          'query': normalizeSearchTitle(title),
          'include_adult': 'false',
        };
        if (language != null) queryParams['language'] = language;
        if (year != null && year > 0) {
          queryParams['first_air_date_year'] = year.toString();
        }

        final response =
            await _dio.get('/search/tv', queryParameters: queryParams);
        final results = response.data['results'] as List?;
        if (results != null && results.isNotEmpty) {
          return results.first['id'] as int;
        }
        return null;
      },
      context: 'TmdbService.searchTvId',
      fallbackValue: null,
    );
    return result.valueOrNull;
  }

  /// Recherche légère d'une série : renvoie directement une entrée de
  /// classement (genres résolus, note, année) à partir du 1er résultat TMDB.
  /// Une seule requête par série, mise en cache Hive (même TTL 24 h).
  /// Utilisée pour enrichir les cartes de la grille Séries en arrière-plan.
  Future<TmdbRankEntry?> searchTvLight(String title, {int? year}) async {
    return _searchTvLight(title, year: year, verified: false);
  }

  Future<TmdbRankEntry?> searchTvLightVerified(String title, int year) =>
      _searchTvLight(title, year: year, verified: true);

  Future<TmdbRankEntry?> _searchTvLight(
    String title, {
    int? year,
    required bool verified,
  }) async {
    if (!hasApiKey) return null;

    final cacheKey = _cacheKey('gridTv', title, year ?? 0);
    final cached = _getCached(
      cacheKey,
      (d) => TmdbRankEntry.fromTvJson(d),
      ttl: _lightCacheTtl,
    );
    if (cached != null) {
      _lightHits++;
      return !verified || _matchesLightIdentity(cached, title, year)
          ? cached
          : null;
    }
    if (_hasFreshEmpty(cacheKey, _negativeLightCacheTtl)) {
      _lightNegativeHits++;
      return null;
    }

    _lightMisses++;
    await Future<void>.delayed(Duration.zero);
    await _waitForRateLimit();

    final result = await safeAsync<TmdbRankEntry?>(
      () async {
        final normalizeWatch = Stopwatch()..start();
        final query = normalizeSearchTitle(title);
        _lightNormalizeMicros += normalizeWatch.elapsedMicroseconds;
        _logLightStats();
        final queryParams = <String, String>{
          'query': query,
          'include_adult': 'false',
        };
        if (year != null && year > 0) {
          queryParams['first_air_date_year'] = year.toString();
        }
        final response =
            await _dio.get('/search/tv', queryParameters: queryParams);
        final results = response.data['results'] as List?;
        if (results == null || results.isEmpty) {
          // Cache un résultat "vide" pour éviter de re-chercher sans cesse.
          await _setCache(cacheKey, const <String, dynamic>{});
          return null;
        }
        final raw = verified
            ? selectVerifiedLightResult(results, title, year, isTv: true)
            : Map<String, dynamic>.from(results.first as Map);
        if (raw == null) return null;
        final entry = TmdbRankEntry.fromTvJson(raw);
        await _setCache(
          cacheKey,
          raw,
        );
        return entry;
      },
      context: 'TmdbService.searchTvLight',
      fallbackValue: null,
    );
    return result.valueOrNull;
  }

  /// Détails d'une série TV
  Future<SeriesDetail?> getTvDetail(
    int tmdbId, {
    String? language,
  }) async {
    if (!hasApiKey) return null;

    final cacheKey = _cacheKey(
      'tv',
      language == null ? tmdbId.toString() : '$tmdbId:$language',
    );
    final cached = _getCached(cacheKey, (d) => _parseTvDetail(d, tmdbId));
    if (cached != null) return cached;

    await _waitForRateLimit();

    final result = await safeAsync<SeriesDetail?>(
      () async {
        final response = await _dio.get(
          '/tv/$tmdbId',
          queryParameters: {
            'append_to_response':
                'aggregate_credits,external_ids,keywords,videos',
            if (language != null) 'language': language,
          },
        );

        final detail = _parseTvDetail(response.data, tmdbId);
        await _setCache(cacheKey, response.data);
        return detail;
      },
      context: 'TmdbService.getTvDetail',
      fallbackValue: null,
    );
    return result.valueOrNull;
  }

  /// Détails d'une saison (pour guest stars)
  Future<Map<int, List<Actor>>?> getSeasonGuestStars(
    int tmdbId,
    List<int> seasonNumbers,
  ) async {
    if (!hasApiKey) return null;

    final guestStarsMap = <int, List<Actor>>{};

    for (final seasonNum in seasonNumbers) {
      if (seasonNum == 0) continue; // Skip specials
      await _waitForRateLimit();

      final seasonGuestsResult = await safeAsync<List<Actor>>(
        () async {
          final response = await _dio.get('/tv/$tmdbId/season/$seasonNum');
          final episodes = response.data['episodes'] as List<dynamic>? ?? [];

          final seasonGuests = <Actor>[];
          for (final ep in episodes) {
            final guestStars = ep['guest_stars'] as List<dynamic>? ?? [];
            for (final guest in guestStars) {
              final actor = _parseActor(guest, ActorSource.tmdb)
                  .copyWith(isGuestStar: true);
              // Éviter les doublons par ID
              if (!seasonGuests.any((a) => a.id == actor.id)) {
                seasonGuests.add(actor);
              }
            }
          }

          return seasonGuests;
        },
        context: 'TmdbService.getSeasonGuestStars',
        fallbackValue: const <Actor>[],
      );
      final seasonGuests = seasonGuestsResult.getOrElse(const <Actor>[]);

      if (seasonGuests.isNotEmpty) {
        guestStarsMap[seasonNum] = seasonGuests;
      }
    }

    return guestStarsMap.isEmpty ? null : guestStarsMap;
  }

  SeriesDetail _parseTvDetail(Map<String, dynamic> data, int tmdbId) {
    final externalIds = data['external_ids'] as Map<String, dynamic>? ?? {};
    final imdbId = externalIds['imdb_id'] as String? ?? '';
    final tvmazeId = externalIds['tvmaze_id'] as int? ?? 0;

    final aggregateCredits =
        data['aggregate_credits'] as Map<String, dynamic>? ?? {};
    final castList = (aggregateCredits['cast'] as List<dynamic>? ?? [])
        .map((e) => _parseActor(e, ActorSource.tmdb))
        .toList();

    final networks = (data['networks'] as List<dynamic>? ?? [])
        .map((n) => n['name'] as String)
        .toList();

    final keywordsData = data['keywords'] as Map<String, dynamic>? ?? {};
    final keywords = (keywordsData['results'] as List<dynamic>? ?? [])
        .map((k) => k['name'] as String)
        .toList();

    final genres = (data['genres'] as List<dynamic>? ?? [])
        .map((g) => g['name'] as String)
        .join(', ');

    final firstAirDate = data['first_air_date'] as String? ?? '';
    final lastAirDate = data['last_air_date'] as String?;

    return SeriesDetail(
      id: data['id'].toString(),
      title: data['name'] ?? '',
      description: data['overview'] ?? '',
      coverUrl: data['poster_path'] != null
          ? '$_imageBaseUrl/w500${data['poster_path']}'
          : '',
      year: _parseYear(firstAirDate),
      genre: genres,
      director: '', // TV shows don't have a single director
      rating: (data['vote_average'] as num?)?.toDouble() ?? 0,
      pegi: _parseCertification(data),
      episodes: const [],
      tmdbId: tmdbId,
      imdbId: imdbId,
      tvmazeId: tvmazeId,
      runtime: (data['episode_run_time'] as List<dynamic>? ?? []).firstOrNull
              as int? ??
          0,
      keywords: keywords,
      networks: networks,
      status: data['status'] ?? '',
      firstAirDate: firstAirDate,
      lastAirDate: lastAirDate,
      numberOfSeasons: data['number_of_seasons'] as int? ?? 0,
      numberOfEpisodes: data['number_of_episodes'] as int? ?? 0,
      originalLanguage: data['original_language'],
      originalName: data['original_name'],
      cast: castList,
      dataSource: 'tmdb',
    );
  }

  // ==================== HELPERS ====================

  Actor _parseActor(Map<String, dynamic> map, ActorSource source) {
    return Actor(
      id: map['id']?.toString() ?? map['cast_id']?.toString() ?? '',
      name: map['name'] ?? map['original_name'] ?? '',
      character: map['character'] ?? map['role'] ?? '',
      profilePath: map['profile_path'] ?? '',
      order: map['order'] ?? 0,
      isGuestStar: map['guest_star'] == true,
      source: source,
    );
  }

  int _parseYear(String? dateStr) {
    if (dateStr == null || dateStr.isEmpty) return 0;
    final match = RegExp(r'^(\d{4})').firstMatch(dateStr);
    return match != null ? int.tryParse(match.group(1)!) ?? 0 : 0;
  }

  String _extractDirector(List<CrewMember> crew) {
    final directors = crew
        .where(
          (m) =>
              m.department.toLowerCase() == 'directing' &&
              m.job.toLowerCase().contains('director'),
        )
        .toList();
    return directors.isNotEmpty ? directors.first.name : '';
  }

  String _parseCertification(Map<String, dynamic> data) {
    final releaseDates = data['release_dates'] as Map<String, dynamic>?;
    if (releaseDates == null) return '';
    final results = releaseDates['results'] as List<dynamic>? ?? [];
    String? usCertification;
    for (final entry in results) {
      final country = entry['iso_3166_1'] as String? ?? '';
      final dates = entry['release_dates'] as List<dynamic>? ?? [];
      if (dates.isEmpty) continue;
      final certification = dates.first['certification'] as String? ?? '';
      if (certification.trim().isEmpty) continue;
      if (country == 'FR') return certification.trim();
      if (country == 'US' && usCertification == null) {
        usCertification = certification.trim();
      }
    }
    return usCertification ?? '';
  }

  // ==================== CLASSEMENTS (FlixPatrol / Popular) ====================

  /// Charge un endpoint de classement (popular, trending, top_rated, etc.),
  /// via le cache partagé (TTL 24 h) et le rate limiter.
  Future<List<TmdbRankEntry>> getRankings(
    String path, {
    int page = 1,
    required bool isTv,
  }) async {
    if (!hasApiKey) return const <TmdbRankEntry>[];
    final cacheKey = _cacheKey(isTv ? 'rank_tv' : 'rank_movie', '$path:$page');
    // Chemin cache : NON protege par `safeAsync` (contrairement au chemin
    // reseau plus bas). Une entree de cache illisibile faisait echouer tout le
    // classement, donc le signal « recommandation » du matchmaking de groupe.
    final cached = _getCached(cacheKey, (d) {
      final results = d['results'];
      if (results is! List) return <TmdbRankEntry>[];
      final out = <TmdbRankEntry>[];
      for (final r in results) {
        if (r is! Map) continue;
        try {
          final map = Map<String, dynamic>.from(r);
          out.add(
            isTv
                ? TmdbRankEntry.fromTvJson(map)
                : TmdbRankEntry.fromMovieJson(map),
          );
        } catch (_) {
          // entree de cache illisible ignoree
        }
      }
      return out;
    });
    if (cached != null) return cached;

    await _waitForRateLimit();

    final result = await safeAsync<List<TmdbRankEntry>>(
      () async {
        final response = await _dio.get(
          path,
          queryParameters: {
            if (page > 1) 'page': '$page',
            'region': 'FR',
          },
        );
        if (response.data == null) return const <TmdbRankEntry>[];
        await _setCache(cacheKey, response.data);
        final results = response.data['results'] as List<dynamic>? ?? [];
        return results
            .map(
              (r) => isTv
                  ? TmdbRankEntry.fromTvJson(Map<String, dynamic>.from(r))
                  : TmdbRankEntry.fromMovieJson(Map<String, dynamic>.from(r)),
            )
            .toList();
      },
      context: 'TmdbService.getRankings',
      fallbackValue: const <TmdbRankEntry>[],
    );
    return result.getOrElse(const <TmdbRankEntry>[]);
  }

  /// Ferme le cache
  Future<void> dispose() async {
    if (_cacheBox != null && _cacheBox!.isOpen) {
      await _cacheBox!.close();
    }
  }

  // ==================== SIMILAIRES / RECOMMANDATIONS ====================

  /// Films similaires (endpoint TMDB /movie/{id}/similar)
  Future<List<TmdbRankEntry>> getSimilarMovies(
    int tmdbId, {
    int page = 1,
  }) async {
    if (!hasApiKey) return const <TmdbRankEntry>[];
    final cacheKey = _cacheKey('similar_movie', '$tmdbId:$page');
    final cached = _getCached(cacheKey, (d) {
      final results = d['results'] as List<dynamic>? ?? [];
      return results
          .map((r) => TmdbRankEntry.fromMovieJson(Map<String, dynamic>.from(r)))
          .toList();
    });
    if (cached != null) return cached;

    await _waitForRateLimit();

    final result = await safeAsync<List<TmdbRankEntry>>(
      () async {
        final response = await _dio.get(
          '/movie/$tmdbId/similar',
          queryParameters: {
            if (page > 1) 'page': '$page',
            'region': 'FR',
          },
        );
        if (response.data == null) return const <TmdbRankEntry>[];
        await _setCache(cacheKey, response.data);
        final results = response.data['results'] as List<dynamic>? ?? [];
        return results
            .map(
              (r) => TmdbRankEntry.fromMovieJson(Map<String, dynamic>.from(r)),
            )
            .toList();
      },
      context: 'TmdbService.getSimilarMovies',
      fallbackValue: const <TmdbRankEntry>[],
    );
    return result.getOrElse(const <TmdbRankEntry>[]);
  }

  /// Séries similaires (endpoint TMDB /tv/{id}/similar)
  Future<List<TmdbRankEntry>> getSimilarTv(int tmdbId, {int page = 1}) async {
    if (!hasApiKey) return const <TmdbRankEntry>[];
    final cacheKey = _cacheKey('similar_tv', '$tmdbId:$page');
    final cached = _getCached(cacheKey, (d) {
      final results = d['results'] as List<dynamic>? ?? [];
      return results
          .map((r) => TmdbRankEntry.fromTvJson(Map<String, dynamic>.from(r)))
          .toList();
    });
    if (cached != null) return cached;

    await _waitForRateLimit();

    final result = await safeAsync<List<TmdbRankEntry>>(
      () async {
        final response = await _dio.get(
          '/tv/$tmdbId/similar',
          queryParameters: {
            if (page > 1) 'page': '$page',
            'region': 'FR',
          },
        );
        if (response.data == null) return const <TmdbRankEntry>[];
        await _setCache(cacheKey, response.data);
        final results = response.data['results'] as List<dynamic>? ?? [];
        return results
            .map((r) => TmdbRankEntry.fromTvJson(Map<String, dynamic>.from(r)))
            .toList();
      },
      context: 'TmdbService.getSimilarTv',
      fallbackValue: const <TmdbRankEntry>[],
    );
    return result.getOrElse(const <TmdbRankEntry>[]);
  }

  /// Recommandations films (endpoint TMDB /movie/{id}/recommendations)
  Future<List<TmdbRankEntry>> getMovieRecommendations(
    int tmdbId, {
    int page = 1,
  }) async {
    if (!hasApiKey) throw StateError('TMDB API key is not configured');
    final cacheKey = _cacheKey('rec_movie', '$tmdbId:$page');
    final cached = _getCached(cacheKey, (d) {
      final results = d['results'] as List<dynamic>? ?? [];
      return results
          .map((r) => TmdbRankEntry.fromMovieJson(Map<String, dynamic>.from(r)))
          .toList();
    });
    if (cached != null) return cached;

    await _waitForRateLimit();

    final result = await safeAsync<List<TmdbRankEntry>>(
      () async {
        final response = await _dio.get(
          '/movie/$tmdbId/recommendations',
          queryParameters: {
            if (page > 1) 'page': '$page',
            'region': 'FR',
          },
        );
        if (response.data == null || response.data['results'] is! List) {
          throw const FormatException('Invalid TMDB recommendations response');
        }
        await _setCache(cacheKey, response.data);
        final results = response.data['results'] as List<dynamic>? ?? [];
        return results
            .map(
              (r) => TmdbRankEntry.fromMovieJson(Map<String, dynamic>.from(r)),
            )
            .toList();
      },
      context: 'TmdbService.getMovieRecommendations',
    );
    return result.getOrThrow();
  }

  /// Recommandations séries (endpoint TMDB /tv/{id}/recommendations)
  Future<List<TmdbRankEntry>> getTvRecommendations(
    int tmdbId, {
    int page = 1,
  }) async {
    if (!hasApiKey) return const <TmdbRankEntry>[];
    final cacheKey = _cacheKey('rec_tv', '$tmdbId:$page');
    final cached = _getCached(cacheKey, (d) {
      final results = d['results'] as List<dynamic>? ?? [];
      return results
          .map((r) => TmdbRankEntry.fromTvJson(Map<String, dynamic>.from(r)))
          .toList();
    });
    if (cached != null) return cached;

    await _waitForRateLimit();

    final result = await safeAsync<List<TmdbRankEntry>>(
      () async {
        final response = await _dio.get(
          '/tv/$tmdbId/recommendations',
          queryParameters: {
            if (page > 1) 'page': '$page',
            'region': 'FR',
          },
        );
        if (response.data == null) return const <TmdbRankEntry>[];
        await _setCache(cacheKey, response.data);
        final results = response.data['results'] as List<dynamic>? ?? [];
        return results
            .map((r) => TmdbRankEntry.fromTvJson(Map<String, dynamic>.from(r)))
            .toList();
      },
      context: 'TmdbService.getTvRecommendations',
      fallbackValue: const <TmdbRankEntry>[],
    );
    return result.getOrElse(const <TmdbRankEntry>[]);
  }
}
