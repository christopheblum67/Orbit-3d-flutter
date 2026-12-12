import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:orbit_3d_flutter/models/cast.dart';
import 'package:orbit_3d_flutter/models/download.dart';
import 'package:orbit_3d_flutter/models/duration_adapter.dart';
import 'package:orbit_3d_flutter/models/movie.dart';
import 'package:orbit_3d_flutter/models/movie_detail.dart';
import 'package:orbit_3d_flutter/models/series.dart';
import 'package:orbit_3d_flutter/models/series_detail.dart';
import 'package:orbit_3d_flutter/services/download_snapshot.dart';

void main() {
  test('movie snapshot retains source and enriched fields', () {
    final movie = Movie(
      id: 'm1',
      title: 'Film',
      description: 'Synopsis source',
      posterUrl: '',
      year: 2020,
      genre: 'Drame',
      director: '',
      rating: 7,
      pegi: '18',
      streamId: 'm1',
    );
    final detail = MovieDetail.fromMovie(movie).copyWith(
      description: 'Synopsis enrichi',
      cast: [
        Actor(id: 'a', name: 'Acteur', character: 'Rôle', profilePath: ''),
      ],
      keywords: ['mot'],
      tagline: 'Accroche',
      tmdbId: 12,
    );
    final restored = DownloadSnapshot.decode(
      DownloadMovieSnapshot(movie: movie, detail: detail).encode(),
    ) as DownloadMovieSnapshot;
    expect(restored.movie.description, 'Synopsis source');
    expect(restored.movie.pegi, '18');
    expect(restored.detail.description, 'Synopsis enrichi');
    expect(restored.detail.cast.single.character, 'Rôle');
    expect(restored.detail.keywords, ['mot']);
    expect(restored.detail.tagline, 'Accroche');
    expect(restored.detail.tmdbId, 12);
  });

  test('episode snapshot preserves series and raw stream reference', () {
    final episode = Episode(
      id: 'e1',
      title: 'Épisode',
      season: 2,
      episodeNumber: 3,
      streamId: 'e1.mkv',
    );
    final series = Series(
      id: 's1',
      title: 'Série',
      description: 'Synopsis',
      coverUrl: '',
      year: 2020,
      genre: 'Drame',
      director: '',
      rating: 8,
      pegi: '16',
      episodes: [episode],
    );
    final restored = DownloadSnapshot.decode(
      DownloadEpisodeSnapshot(
        series: series,
        episode: episode,
        catalogSeries: series,
        detail: SeriesDetail.fromSeries(series).copyWith(
          description: 'Synopsis enrichi',
          networks: ['Chaîne'],
          guestStarsPerSeason: {
            2: [
              Actor(id: 'a', name: 'Invité', character: 'Rôle', profilePath: ''),
            ],
          },
        ),
      ).encode(),
    ) as DownloadEpisodeSnapshot;
    expect(restored.series.description, 'Synopsis');
    expect(restored.catalogSeries!.description, 'Synopsis');
    expect(restored.series.episodes.single.streamReference, 'e1.mkv');
    expect(restored.episode.season, 2);
    expect(restored.episode.episodeNumber, 3);
    expect(restored.episode.streamReference, 'e1.mkv');
    expect(restored.detail!.description, 'Synopsis enrichi');
    expect(restored.detail!.networks, ['Chaîne']);
    expect(restored.detail!.guestStarsPerSeason[2]!.single.name, 'Invité');
  });

  test('unknown snapshot versions are rejected', () {
    expect(
      () => DownloadSnapshot.decode('{"version":2,"type":"vod"}'),
      throwsFormatException,
    );
  });

  test('Hive preserves snapshot independently with legacy null support',
      () async {
    final dir = await Directory.systemTemp.createTemp('orbit-download-test-');
    Hive.init(dir.path);
    Hive.registerAdapter(DownloadStatusAdapter());
    Hive.registerAdapter(DownloadProgressAdapter());
    Hive.registerAdapter(DownloadTaskAdapter());
    Hive.registerAdapter(DurationAdapter());
    addTearDown(() async {
      await Hive.close();
      await dir.delete(recursive: true);
    });
    final box = await Hive.openBox<DownloadTask>('snapshot-test');
    DownloadTask task(String id, String? snapshot) => DownloadTask(
          id: id,
          mediaItemId: id,
          title: id,
          streamUrl: 'https://example.test/a',
          contentType: 'vod',
          createdAt: DateTime(2026),
          metadataSnapshot: snapshot,
        );
    await box.put('new', task('new', '{"version":1}'));
    await box.put('old', task('old', null));
    await box.close();
    final reopened = await Hive.openBox<DownloadTask>('snapshot-test');
    expect(reopened.get('new')!.metadataSnapshot, '{"version":1}');
    expect(reopened.get('old')!.metadataSnapshot, isNull);
  });
}
