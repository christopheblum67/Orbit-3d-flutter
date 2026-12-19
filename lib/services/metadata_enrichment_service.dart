import 'package:orbit_3d_flutter/core/utils/app_log.dart';
import 'package:orbit_3d_flutter/models/movie.dart';
import 'package:orbit_3d_flutter/models/movie_detail.dart';
import 'package:orbit_3d_flutter/models/series.dart';
import 'package:orbit_3d_flutter/models/series_detail.dart';
import 'package:orbit_3d_flutter/models/cast.dart';
import 'package:orbit_3d_flutter/services/api_service.dart';
import 'package:orbit_3d_flutter/services/omdb_service.dart';
import 'package:orbit_3d_flutter/services/tmdb_service.dart';
import 'package:orbit_3d_flutter/services/tvmaze_service.dart';
import 'package:orbit_3d_flutter/core/utils/safe_async.dart';

/// Orchestrateur principal d'enrichissement des métadonnées
/// Chaîne les fallbacks : Xtream → TMDB/TVmaze → OMDB
class MetadataEnrichmentService {
  final ApiService _api;
  final TmdbService _tmdb;
  final TvmazeService _tvmaze;
  final OmdbService _omdb;

  MetadataEnrichmentService({
    required ApiService api,
    required TmdbService tmdb,
    required TvmazeService tvmaze,
    required OmdbService omdb,
  })  : _api = api,
        _tmdb = tmdb,
        _tvmaze = tvmaze,
        _omdb = omdb;

  /// Enrichit un film (VOD) avec toutes les métadonnées disponibles
  ///
  /// ## Isolation des sources
  ///
  /// Chaque appel réseau est enveloppé dans [safeAsync]. Sans cela, une seule
  /// source indisponible (TMDB en timeout, OMDb hors quota, TVmaze injoignable)
  /// faisait échouer [enrichMovie] **entièrement** et l'écran de détail
  /// n'affichait qu'une erreur — alors même que les données Xtream, elles,
  /// étaient bien arrivées. L'enrichissement est un bonus : il ne doit jamais
  /// pouvoir faire perdre la fiche de base.
  Future<MovieDetail> enrichMovie(Movie movie) async {
    final watch = Stopwatch()..start();
    void mark(String step) =>
        logDiag('DETAIL movie enrich step=$step ms=${watch.elapsedMilliseconds}');
    // 0. XTREAM BASE (sans clé) : `get_vod_info` du panel fournit déjà
    //    synopsis, année, genre, réalisateur, note, PEGI et parfois cast/crew
    //    réels (format TMDB-like) en plus des données de liste.
    // `get_vod_info` peut échouer (panel lent, série de films, réseau instable).
    // On retombe alors sur la donnée de grille : une fiche partielle vaut
    // toujours mieux qu'un écran d'erreur.
    final xtreamMovie =
        (await safeAsync<Movie>(() => _api.fetchMovieDetail(movie)))
                .valueOrNull ??
            movie;
    mark('xtream');
    var detail = MovieDetail.fromMovie(xtreamMovie);
    final credits = (await safeAsync<MovieCredits?>(
      () => _api.fetchMovieCredits(xtreamMovie.id),
    ))
        .valueOrNull;
    mark('credits');
    if (credits != null &&
        (credits.cast.isNotEmpty || credits.crew.isNotEmpty)) {
      detail = detail.copyWith(
        cast: credits.cast,
        crew: credits.crew,
      );
    }

    // 1. TMDB PRIMAIRE (ID fourni par le panel, sinon recherche par titre)
    if (_tmdb.hasApiKey) {
      await safeAsync<void>(() async {
        // `get_vod_info` expose souvent `tmdb_id` : on l'utilise directement
        // pour éviter une recherche approximative (et les faux positifs sur
        // les remakes) ainsi qu'un appel réseau superflu.
        int? tmdbId = xtreamMovie.tmdbId > 0 ? xtreamMovie.tmdbId : null;

        tmdbId ??= await _tmdb.searchMovieId(
          movie.title,
          year: movie.year > 0 ? movie.year : null,
        );

        tmdbId ??= await _tmdb.searchMovieId(movie.title);

        if (tmdbId != null) {
          final tmdbDetail = await _tmdb.getMovieDetail(tmdbId);
          if (tmdbDetail != null) {
            // Toujours prioritaire sur cast/crew/toutes métadonnées TMDB
            detail = _mergeMovieDetail(detail, tmdbDetail);
          }
        }
      });
    }

    // 2. OMDB FALLBACK (si année/runtime/director manquent)
    mark('tmdb');
    if (detail.year == 0 ||
        detail.runtime == 0 ||
        detail.director.isEmpty ||
        detail.imdbId.isEmpty) {
      await safeAsync<void>(() async {
        final omdbDetail = await _omdb.fillMissingMovie(detail);
        if (omdbDetail != detail) {
          detail = _mergeMovieDetail(detail, omdbDetail);
        }
      });
    }

    // 3. TVMAZE FALLBACK COMPLET (si cast/année/genre manquants) :
    //    comble aussi les métadonnées (année, genre, affiche, pays, langues)
    //    comme pour les séries, pas seulement le casting.
    mark('omdb');
    if (detail.cast.isEmpty || detail.year == 0 || detail.genre.isEmpty) {
      await safeAsync<void>(() async {
        // TVmaze n'a pas besoin de clé ; on passe l'année pour désambiguïser
        // (remakes, séquelles) dans la recherche de films.
        final tvmazeId = await _tvmaze.searchMovieId(
          movie.title,
          year: movie.year > 0 ? movie.year : null,
        );
        if (tvmazeId != null) {
          final tvmazeDetail = await _tvmaze.getMovieDetail(tvmazeId);
          if (tvmazeDetail != null) {
            detail = _mergeMovieDetail(detail, tvmazeDetail);
          }
        }
      });
    }

    return detail;
  }

  /// Enrichit une série avec toutes les métadonnées disponibles
  Future<SeriesDetail> enrichSeries(Series series) async {
    var detail = SeriesDetail.fromSeries(series);

    await safeAsync<void>(() async {
      final tvmazeId = await _tvmaze.searchShowId(series.title);
      if (tvmazeId == null) return;
      final tvmazeDetail = await _tvmaze.getShowDetail(tvmazeId);
      if (tvmazeDetail != null) {
        detail = _mergeSeriesDetail(detail, tvmazeDetail);
      }
    }, context: 'MetadataEnrichmentService.series.tvmaze',);

    if (_tmdb.hasApiKey) {
      await safeAsync<void>(() async {
        var tmdbId = detail.tmdbId > 0
            ? detail.tmdbId
            : await _tmdb.searchTvId(
                series.title,
                year: series.year > 0 ? series.year : null,
              );
        if (tmdbId == null && series.year > 0) {
          tmdbId = await _tmdb.searchTvId(series.title);
        }
        if (tmdbId == null) return;
        final tmdbDetail = await _tmdb.getTvDetail(tmdbId);
        if (tmdbDetail == null) return;
        detail =
            _mergeSeriesDetail(detail, tmdbDetail).copyWith(tmdbId: tmdbId);

        if (detail.guestStarsPerSeason.isEmpty) {
          final seasonNumbers = detail.episodes
              .map((e) => e.season)
              .where((s) => s > 0)
              .toSet()
              .toList();
          final guestStars =
              await _tmdb.getSeasonGuestStars(tmdbId, seasonNumbers);
          if (guestStars != null && guestStars.isNotEmpty) {
            detail = detail.copyWith(guestStarsPerSeason: guestStars);
          }
        }
      }, context: 'MetadataEnrichmentService.series.tmdb',);
    }

    if (detail.year == 0 || detail.runtime == 0 || detail.networks.isEmpty) {
      await safeAsync<void>(() async {
        final omdbDetail = await _omdb.fillMissingSeries(detail);
        if (omdbDetail != detail) {
          detail = _mergeSeriesDetail(detail, omdbDetail);
        }
      }, context: 'MetadataEnrichmentService.series.omdb',);
    }

    return detail;
  }

  // ==================== MERGE HELPERS ====================

  MovieDetail _mergeMovieDetail(MovieDetail base, MovieDetail incoming) {
    // Préserver les données Xtream (streamUrl, etc.) et ne compléter que les manquants
    // Cast/Crew: privilégier systématiquement les données TMDB si disponibles
    return base.copyWith(
      // Métadonnées TMDB/OMDB/TVmaze prennent le dessus si base manquante
      title: base.title.isNotEmpty ? base.title : incoming.title,
      // TMDB supplies the localized synopsis requested for the detail page;
      // prefer it to a non-localized Xtream overview when it is available.
      description:
          incoming.dataSource == 'tmdb' && incoming.description.isNotEmpty
              ? incoming.description
              : base.description.isNotEmpty
                  ? base.description
                  : incoming.description,
      posterUrl:
          base.posterUrl.isNotEmpty ? base.posterUrl : incoming.posterUrl,
      year: base.year > 0 ? base.year : incoming.year,
      genre: base.genre.isNotEmpty ? base.genre : incoming.genre,
      director: base.director.isNotEmpty ? base.director : incoming.director,
      rating: base.rating > 0 ? base.rating : incoming.rating,
      pegi: base.pegi.isNotEmpty ? base.pegi : incoming.pegi,
      // IDs externes
      imdbId: base.imdbId.isNotEmpty ? base.imdbId : incoming.imdbId,
      tmdbId: incoming.tmdbId > 0 ? incoming.tmdbId : base.tmdbId,
      tvmazeId: incoming.tvmazeId > 0 ? incoming.tvmazeId : base.tvmazeId,
      // Enrichis
      runtime: incoming.runtime > 0 ? incoming.runtime : base.runtime,
      keywords:
          incoming.keywords.isNotEmpty ? incoming.keywords : base.keywords,
      originCountry: incoming.originCountry.isNotEmpty
          ? incoming.originCountry
          : base.originCountry,
      spokenLanguages: incoming.spokenLanguages.isNotEmpty
          ? incoming.spokenLanguages
          : base.spokenLanguages,
      budget: incoming.budget > 0 ? incoming.budget : base.budget,
      revenue: incoming.revenue > 0 ? incoming.revenue : base.revenue,
      status: incoming.status.isNotEmpty ? incoming.status : base.status,
      tagline: (incoming.tagline != null && incoming.tagline!.isNotEmpty)
          ? incoming.tagline
          : base.tagline,
      voteCount: incoming.voteCount > 0 ? incoming.voteCount : base.voteCount,
      productionCompanies: incoming.productionCompanies.isNotEmpty
          ? incoming.productionCompanies
          : base.productionCompanies,
      certification:
          (incoming.certification != null && incoming.certification!.isNotEmpty)
              ? incoming.certification
              : base.certification,
      trailerUrl: incoming.trailerUrl ?? base.trailerUrl,
      backdropUrl: incoming.backdropUrl ?? base.backdropUrl,
      originalLanguage: incoming.originalLanguage ?? base.originalLanguage,
      originalTitle: incoming.originalTitle ?? base.originalTitle,
      // Cast/Crew (toujours privilégier TMDB si disponible)
      cast: incoming.cast.isNotEmpty ? incoming.cast : base.cast,
      crew: incoming.crew.isNotEmpty ? incoming.crew : base.crew,
      // Source tracking
      dataSource: incoming.dataSource,
      aiGenerated: incoming.aiGenerated,
    );
  }

  SeriesDetail _mergeSeriesDetail(SeriesDetail base, SeriesDetail incoming) {
    return base.copyWith(
      title: base.title.isNotEmpty ? base.title : incoming.title,
      description:
          incoming.dataSource == 'tmdb' && incoming.description.isNotEmpty
              ? incoming.description
              : base.description.isNotEmpty
                  ? base.description
                  : incoming.description,
      coverUrl: base.coverUrl.isNotEmpty ? base.coverUrl : incoming.coverUrl,
      year: base.year > 0 ? base.year : incoming.year,
      genre: base.genre.isNotEmpty ? base.genre : incoming.genre,
      director: base.director.isNotEmpty ? base.director : incoming.director,
      rating: base.rating > 0 ? base.rating : incoming.rating,
      pegi: base.pegi.isNotEmpty ? base.pegi : incoming.pegi,
      imdbId: base.imdbId.isNotEmpty ? base.imdbId : incoming.imdbId,
      tvmazeId: incoming.tvmazeId > 0 ? incoming.tvmazeId : base.tvmazeId,
      tmdbId: incoming.tmdbId > 0 ? incoming.tmdbId : base.tmdbId,
      runtime: incoming.runtime > 0 ? incoming.runtime : base.runtime,
      keywords:
          incoming.keywords.isNotEmpty ? incoming.keywords : base.keywords,
      networks:
          incoming.networks.isNotEmpty ? incoming.networks : base.networks,
      status: incoming.status.isNotEmpty ? incoming.status : base.status,
      firstAirDate: incoming.firstAirDate.isNotEmpty
          ? incoming.firstAirDate
          : base.firstAirDate,
      lastAirDate: incoming.lastAirDate ?? base.lastAirDate,
      numberOfSeasons: incoming.numberOfSeasons > 0
          ? incoming.numberOfSeasons
          : base.numberOfSeasons,
      numberOfEpisodes: incoming.numberOfEpisodes > 0
          ? incoming.numberOfEpisodes
          : base.numberOfEpisodes,
      originalLanguage: incoming.originalLanguage ?? base.originalLanguage,
      originalName: incoming.originalName ?? base.originalName,
      guestStarsPerSeason: incoming.guestStarsPerSeason.isNotEmpty
          ? incoming.guestStarsPerSeason
          : base.guestStarsPerSeason,
      cast: base.cast.isNotEmpty ? base.cast : incoming.cast,
      dataSource: incoming.dataSource,
      aiGenerated: incoming.aiGenerated,
    );
  }

  /// Photo déterministe générée à partir du nom d'un acteur (aucune clé API).
  /// i.pravatar.cc sert des portraits stables indexés 1..70 (CDN libre, sans clé).
  static String avatarUrlFor(String actorName) {
    final clean = actorName.trim().toLowerCase();
    if (clean.isEmpty) return '';
    final seed =
        clean.codeUnits.fold<int>(0, (acc, u) => (acc * 31 + u) & 0x7fffffff);
    final img = seed % 70 + 1;
    return 'https://i.pravatar.cc/300?img=$img';
  }
}
