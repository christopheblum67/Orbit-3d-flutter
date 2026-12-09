import 'dart:convert';

import 'package:orbit_3d_flutter/models/cast.dart';
import 'package:orbit_3d_flutter/models/movie.dart';
import 'package:orbit_3d_flutter/models/movie_detail.dart';
import 'package:orbit_3d_flutter/models/series.dart';
import 'package:orbit_3d_flutter/models/series_detail.dart';

Map<String, Object?> _actor(Actor a) => {
      'id': a.id,
      'name': a.name,
      'character': a.character,
      'profile': a.profilePath,
      'order': a.order,
      'guest': a.isGuestStar,
      'source': a.source.name,
    };

Actor _readActor(Map<String, dynamic> a) => Actor(
      id: a['id'] as String,
      name: a['name'] as String,
      character: a['character'] as String,
      profilePath: a['profile'] as String,
      order: a['order'] as int,
      isGuestStar: a['guest'] as bool,
      source: ActorSource.values.byName(a['source'] as String),
    );

Map<String, Object?> _crew(CrewMember c) => {
      'id': c.id,
      'name': c.name,
      'job': c.job,
      'department': c.department,
      'profile': c.profilePath,
      'order': c.order,
    };

CrewMember _readCrew(Map<String, dynamic> c) => CrewMember(
      id: c['id'] as String,
      name: c['name'] as String,
      job: c['job'] as String,
      department: c['department'] as String,
      profilePath: c['profile'] as String,
      order: c['order'] as int,
    );

String encodeCatalogMovie(Movie m) => jsonEncode({
      'id': m.id,
      'title': m.title,
      'description': m.description,
      'poster': m.posterUrl,
      'year': m.year,
      'genre': m.genre,
      'director': m.director,
      'rating': m.rating,
      'pegi': m.pegi,
      'category': m.categoryId,
      'stream': m.streamId,
      'extension': m.containerExtension,
      'cast': m.cast.map(_actor).toList(),
      'crew': m.crew.map(_crew).toList(),
      'keywords': m.keywords,
      'runtime': m.runtime,
      'budget': m.budget,
      'revenue': m.revenue,
      'companies': m.productionCompanies,
      'trailer': m.trailerUrl,
      'backdrop': m.backdropUrl,
      'tmdb': m.tmdbId,
      'imdb': m.imdbId,
      'added': m.addedDate?.toIso8601String(),
      'summary': m.isCatalogSummary,
    });

Movie decodeCatalogMovie(String json) {
  final m = jsonDecode(json) as Map<String, dynamic>;
  return Movie(
    id: m['id'] as String,
    title: m['title'] as String,
    description: m['description'] as String,
    posterUrl: m['poster'] as String,
    year: m['year'] as int,
    genre: m['genre'] as String,
    director: m['director'] as String,
    rating: (m['rating'] as num).toDouble(),
    pegi: m['pegi'] as String,
    categoryId: m['category'] as String,
    streamId: m['stream'] as String,
    containerExtension: m['extension'] as String,
    cast: (m['cast'] as List)
        .map((a) => _readActor(a as Map<String, dynamic>))
        .toList(),
    crew: (m['crew'] as List)
        .map((c) => _readCrew(c as Map<String, dynamic>))
        .toList(),
    keywords: (m['keywords'] as List).cast<String>(),
    runtime: m['runtime'] as int,
    budget: m['budget'] as int,
    revenue: m['revenue'] as int,
    productionCompanies: (m['companies'] as List).cast<String>(),
    trailerUrl: m['trailer'] as String,
    backdropUrl: m['backdrop'] as String,
    tmdbId: m['tmdb'] as int,
    imdbId: m['imdb'] as String,
    addedDate: m['added'] == null ? null : DateTime.parse(m['added'] as String),
    isCatalogSummary: m['summary'] as bool? ?? false,
  );
}

String encodeCatalogSeries(Series s) => jsonEncode({
      'id': s.id,
      'title': s.title,
      'description': s.description,
      'cover': s.coverUrl,
      'year': s.year,
      'genre': s.genre,
      'director': s.director,
      'rating': s.rating,
      'pegi': s.pegi,
      'category': s.categoryId,
      'added': s.addedDate?.toIso8601String(),
      'modified': s.lastModifiedDate?.toIso8601String(),
      'episodes': [
        for (final e in s.episodes)
          {
            'id': e.id,
            'title': e.title,
            'season': e.season,
            'number': e.episodeNumber,
            'stream': e.streamReference,
          },
      ],
    });

Series decodeCatalogSeries(String json) {
  final s = jsonDecode(json) as Map<String, dynamic>;
  return Series(
    id: s['id'] as String,
    title: s['title'] as String,
    description: s['description'] as String,
    coverUrl: s['cover'] as String,
    year: s['year'] as int,
    genre: s['genre'] as String,
    director: s['director'] as String,
    rating: (s['rating'] as num).toDouble(),
    pegi: s['pegi'] as String,
    categoryId: s['category'] as String,
    addedDate: s['added'] == null ? null : DateTime.parse(s['added'] as String),
    lastModifiedDate:
        s['modified'] == null ? null : DateTime.parse(s['modified'] as String),
    episodes: [
      for (final item in s['episodes'] as List)
        Episode(
          id: item['id'] as String,
          title: item['title'] as String,
          season: item['season'] as int,
          episodeNumber: item['number'] as int,
          streamId: item['stream'] as String,
        ),
    ],
  );
}

String encodeMovieDetail(MovieDetail m) => jsonEncode({
      'id': m.id,
      'title': m.title,
      'description': m.description,
      'poster': m.posterUrl,
      'year': m.year,
      'genre': m.genre,
      'director': m.director,
      'rating': m.rating,
      'pegi': m.pegi,
      'category': m.categoryId,
      'stream': m.streamId,
      'extension': m.containerExtension,
      'cast': m.cast.map(_actor).toList(),
      'crew': m.crew.map(_crew).toList(),
      'imdb': m.imdbId,
      'tmdb': m.tmdbId,
      'tvmaze': m.tvmazeId,
      'runtime': m.runtime,
      'keywords': m.keywords,
      'countries': m.originCountry,
      'languages': m.spokenLanguages,
      'budget': m.budget,
      'revenue': m.revenue,
      'status': m.status,
      'tagline': m.tagline,
      'votes': m.voteCount,
      'companies': m.productionCompanies,
      'certification': m.certification,
      'trailer': m.trailerUrl,
      'backdrop': m.backdropUrl,
      'originalLanguage': m.originalLanguage,
      'originalTitle': m.originalTitle,
      'ai': m.aiGenerated,
      'source': m.dataSource,
    });

MovieDetail decodeMovieDetail(String json) {
  final m = jsonDecode(json) as Map<String, dynamic>;
  return MovieDetail(
    id: m['id'] as String,
    title: m['title'] as String,
    description: m['description'] as String,
    posterUrl: m['poster'] as String,
    year: m['year'] as int,
    genre: m['genre'] as String,
    director: m['director'] as String,
    rating: (m['rating'] as num).toDouble(),
    pegi: m['pegi'] as String,
    categoryId: m['category'] as String,
    streamId: m['stream'] as String,
    containerExtension: m['extension'] as String,
    cast: (m['cast'] as List)
        .map((a) => _readActor(a as Map<String, dynamic>))
        .toList(),
    crew: (m['crew'] as List)
        .map((c) => _readCrew(c as Map<String, dynamic>))
        .toList(),
    imdbId: m['imdb'] as String,
    tmdbId: m['tmdb'] as int,
    tvmazeId: m['tvmaze'] as int,
    runtime: m['runtime'] as int,
    keywords: (m['keywords'] as List).cast<String>(),
    originCountry: (m['countries'] as List).cast<String>(),
    spokenLanguages: (m['languages'] as List).cast<String>(),
    budget: m['budget'] as int,
    revenue: m['revenue'] as int,
    status: m['status'] as String,
    tagline: m['tagline'] as String?,
    voteCount: m['votes'] as int,
    productionCompanies: (m['companies'] as List).cast<String>(),
    certification: m['certification'] as String?,
    trailerUrl: m['trailer'] as String?,
    backdropUrl: m['backdrop'] as String?,
    originalLanguage: m['originalLanguage'] as String?,
    originalTitle: m['originalTitle'] as String?,
    aiGenerated: m['ai'] as bool,
    dataSource: m['source'] as String,
  );
}

String encodeSeriesDetail(SeriesDetail s) => jsonEncode({
      'base': encodeCatalogSeries(Series(
        id: s.id,
        title: s.title,
        description: s.description,
        coverUrl: s.coverUrl,
        year: s.year,
        genre: s.genre,
        director: s.director,
        rating: s.rating,
        pegi: s.pegi,
        episodes: s.episodes,
        categoryId: s.categoryId,
      ),),
      'imdb': s.imdbId,
      'tvmaze': s.tvmazeId,
      'tmdb': s.tmdbId,
      'runtime': s.runtime,
      'keywords': s.keywords,
      'networks': s.networks,
      'status': s.status,
      'firstAirDate': s.firstAirDate,
      'lastAirDate': s.lastAirDate,
      'numberOfSeasons': s.numberOfSeasons,
      'numberOfEpisodes': s.numberOfEpisodes,
      'originalLanguage': s.originalLanguage,
      'originalName': s.originalName,
      'guestStars': {
        for (final entry in s.guestStarsPerSeason.entries)
          '${entry.key}': entry.value.map(_actor).toList(),
      },
      'cast': s.cast.map(_actor).toList(),
      'ai': s.aiGenerated,
      'source': s.dataSource,
    });

SeriesDetail decodeSeriesDetail(String json) {
  final m = jsonDecode(json) as Map<String, dynamic>;
  final s = decodeCatalogSeries(m['base'] as String);
  return SeriesDetail(
    id: s.id,
    title: s.title,
    description: s.description,
    coverUrl: s.coverUrl,
    year: s.year,
    genre: s.genre,
    director: s.director,
    rating: s.rating,
    pegi: s.pegi,
    episodes: s.episodes,
    categoryId: s.categoryId,
    imdbId: m['imdb'] as String,
    tvmazeId: m['tvmaze'] as int,
    tmdbId: m['tmdb'] as int,
    runtime: m['runtime'] as int,
    keywords: (m['keywords'] as List).cast<String>(),
    networks: (m['networks'] as List).cast<String>(),
    status: m['status'] as String,
    firstAirDate: m['firstAirDate'] as String,
    lastAirDate: m['lastAirDate'] as String?,
    numberOfSeasons: m['numberOfSeasons'] as int,
    numberOfEpisodes: m['numberOfEpisodes'] as int,
    originalLanguage: m['originalLanguage'] as String?,
    originalName: m['originalName'] as String?,
    guestStarsPerSeason: {
      for (final entry in (m['guestStars'] as Map<String, dynamic>).entries)
        int.parse(entry.key): (entry.value as List)
            .map((actor) => _readActor(actor as Map<String, dynamic>))
            .toList(),
    },
    cast: (m['cast'] as List)
        .map((actor) => _readActor(actor as Map<String, dynamic>))
        .toList(),
    aiGenerated: m['ai'] as bool,
    dataSource: m['source'] as String,
  );
}
