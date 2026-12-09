import 'dart:convert';

import 'package:orbit_3d_flutter/models/movie.dart';
import 'package:orbit_3d_flutter/models/movie_detail.dart';
import 'package:orbit_3d_flutter/models/series.dart';
import 'package:orbit_3d_flutter/models/series_detail.dart';
import 'package:orbit_3d_flutter/services/catalog_item_codec.dart';

sealed class DownloadSnapshot {
  const DownloadSnapshot();

  String encode();

  static DownloadSnapshot decode(String encoded) {
    final map = jsonDecode(encoded) as Map<String, dynamic>;
    if (map['version'] != 1) {
      throw const FormatException(
          'Version de fiche hors ligne non prise en charge',);
    }
    switch (map['type']) {
      case 'vod':
        return DownloadMovieSnapshot(
          movie: decodeCatalogMovie(map['movie'] as String),
          detail: decodeMovieDetail(map['detail'] as String),
        );
      case 'series':
        return DownloadEpisodeSnapshot(
          series: decodeCatalogSeries(map['series'] as String),
          catalogSeries: map['catalogSeries'] == null
              ? null
              : decodeCatalogSeries(map['catalogSeries'] as String),
          detail: map['detail'] == null
              ? null
              : decodeSeriesDetail(map['detail'] as String),
          episode: Episode(
            id: map['episodeId'] as String,
            season: map['season'] as int,
            episodeNumber: map['number'] as int,
            title: map['episodeTitle'] as String,
            streamId: map['stream'] as String,
          ),
        );
      default:
        throw const FormatException('Type de fiche hors ligne inconnu');
    }
  }
}

class DownloadMovieSnapshot extends DownloadSnapshot {
  const DownloadMovieSnapshot({required this.movie, required this.detail});

  final Movie movie;
  final MovieDetail detail;

  @override
  String encode() => jsonEncode({
        'version': 1,
        'type': 'vod',
        'movie': encodeCatalogMovie(movie),
        'detail': encodeMovieDetail(detail),
      });
}

class DownloadEpisodeSnapshot extends DownloadSnapshot {
  const DownloadEpisodeSnapshot({
    required this.series,
    required this.episode,
    this.detail,
    this.catalogSeries,
  });

  final Series series;
  final Episode episode;
  final SeriesDetail? detail;
  final Series? catalogSeries;

  @override
  String encode() => jsonEncode({
        'version': 1,
        'type': 'series',
        'series': encodeCatalogSeries(series),
        'catalogSeries':
            catalogSeries == null ? null : encodeCatalogSeries(catalogSeries!),
        'detail': detail == null ? null : encodeSeriesDetail(detail!),
        'episodeId': episode.id,
        'season': episode.season,
        'number': episode.episodeNumber,
        'episodeTitle': episode.title,
        'stream': episode.streamReference,
      });
}
