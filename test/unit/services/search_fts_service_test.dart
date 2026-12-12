import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:orbit_3d_flutter/models/channel.dart';
import 'package:orbit_3d_flutter/models/movie.dart';
import 'package:orbit_3d_flutter/models/favorite_entry.dart';
import 'package:orbit_3d_flutter/models/movie_compact.dart';
import 'package:orbit_3d_flutter/models/series_compact.dart';
import 'package:orbit_3d_flutter/models/series.dart';
import 'package:orbit_3d_flutter/services/api_service.dart';
import 'package:orbit_3d_flutter/services/search_fts_service.dart';
import 'package:orbit_3d_flutter/services/search_service.dart';
import 'package:orbit_3d_flutter/services/tmdb_service.dart';
import 'package:orbit_3d_flutter/services/tvmaze_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Movie movie(String id, String title, String poster) => Movie(
      id: id,
      title: title,
      description: '',
      posterUrl: poster,
      year: 2000,
      genre: '',
      director: '',
      rating: 0,
      pegi: '',
      streamId: id,
      containerExtension: 'mp4',
    );

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late SearchFtsService fts;
  const series = <Series>[];
  const channels = <Channel>[];

  setUp(() => fts = SearchFtsService.forTesting(inMemoryDatabasePath));
  tearDown(() => fts.close());

  test('refreshes posters and removes items when the catalogue changes',
      () async {
    final old = [movie('1', 'Matrix', 'old'), movie('2', 'Matrix Two', 'two')];
    final current = [movie('1', 'Matrix', 'new')];

    Future<List<SearchFtsHit>> search(List<Movie> movies) =>
        fts.searchCatalogue(
          subscriptionId: 'account-a',
          movies: movies,
          series: series,
          channels: channels,
          query: 'matrix',
        );

    expect((await search(old)).map((hit) => hit.posterUrl), contains('old'));
    final hits = await search(current);
    expect(hits, hasLength(1));
    expect(hits.single.posterUrl, 'new');
    expect(hits.single.toSearchItem().originalObject, same(current.single));
  });

  test('serializes overlapping searches across subscriptions', () async {
    final a = [movie('1', 'Matrix A', 'account-a')];
    final b = [movie('1', 'Matrix B', 'account-b')];
    Future<List<SearchFtsHit>> search(String account, List<Movie> movies) =>
        fts.searchCatalogue(
          subscriptionId: account,
          movies: movies,
          series: series,
          channels: channels,
          query: 'matrix',
        );

    final results = await Future.wait([
      search('a', a),
      search('b', b),
      search('a', a),
    ]);
    expect(
      results.map((hits) => hits.single.posterUrl),
      ['account-a', 'account-b', 'account-a'],
    );
    expect(results.last.single.originalObject, same(a.single));
  });

  test('releases catalog references after pending searches', () async {
    final movies = [movie('1', 'Matrix', 'old')];
    Future<List<SearchFtsHit>> search() => fts.searchCatalogue(
          subscriptionId: 'account',
          movies: movies,
          series: series,
          channels: channels,
          query: 'matrix',
        );
    final pending = search();
    final release = fts.releaseCatalogReferences();
    expect((await pending).single.posterUrl, 'old');
    await release;
    movies[0] = movie('1', 'Matrix', 'new');
    expect((await search()).single.posterUrl, 'new');
  });

  test('indexes all entries across multiple insertion batches', () async {
    final movies = [
      for (var i = 0; i < 1001; i++) movie('$i', 'Movie $i', 'poster'),
    ];
    await fts.searchCatalogue(
      subscriptionId: 'account',
      movies: movies,
      series: series,
      channels: channels,
      query: 'movie',
    );
    expect(await fts.count, 1001);
  });

  test('quotes FTS punctuation rather than interpreting it as syntax',
      () async {
    final hits = await fts.searchCatalogue(
      subscriptionId: 'account',
      movies: [movie('1', 'Spider-Man', 'poster')],
      series: series,
      channels: channels,
      query: 'spider-man',
    );
    expect(hits.single.title, 'Spider-Man');
  });

  test('compact catalog results retain playback and series navigation data',
      () async {
    const film = MovieCompact(
      id: 'm1',
      title: 'Matrix',
      posterUrl: 'poster',
      year: 2000,
      genre: 'Science fiction',
      rating: 7,
      categoryId: 'movies',
      streamId: 'https://example.test/film.m3u8',
    );
    const show = SeriesCompact(
      id: 's1',
      title: 'Matrix Series',
      coverUrl: 'cover',
      year: 2001,
      genre: 'Drama',
      rating: 8,
      categoryId: 'series',
    );
    final hits = await fts.searchCompactCatalogue(
      subscriptionId: 'account',
      movies: const [film],
      series: const [show],
      channels: channels,
      query: 'matrix',
    );
    final items = hits.map((hit) => hit.toSearchItem()).toList();
    final movie = items.firstWhere((item) => item.id == 'm1');
    final series = items.firstWhere((item) => item.id == 's1');
    expect(movie.streamUrl, 'https://example.test/film.m3u8');
    expect((movie.originalObject as Movie).rating, 7);
    expect(movie.categoryId, 'movies');
    expect((series.originalObject as Series).id, 's1');
    expect(series.subtitle, '2001 · Drama');
    expect(series.categoryId, 'series');
  });

  test('search service returns playable results from compact catalogs',
      () async {
    final dir = await Directory.systemTemp.createTemp('orbit_search_');
    Hive.init(dir.path);
    await Hive.openBox('search_history');
    final service = SearchService(
      api: ApiService(),
      tmdb: TmdbService(),
      tvmaze: TvmazeService(),
      fts: fts,
      subscriptionId: 'account',
      loadFavorites: () async => const [
        FavoriteEntry(
            type: ContentType.vod,
            id: 'hidden',
            title: 'Matrix caché',
            streamUrl: 'https://example.test/hidden',),
        FavoriteEntry(
            type: ContentType.vod,
            id: 'unknown',
            title: 'Matrix inconnu',
            streamUrl: 'https://example.test/unknown',),
      ],
      loadCatalogue: () async => const SearchCatalogue(
        movies: [
          MovieCompact(
              id: '1',
              title: 'Matrix',
              posterUrl: '',
              year: 2000,
              genre: '',
              rating: 7,
              categoryId: 'movies',
              streamId: 'https://example.test/film.m3u8',),
        ],
      ),
    );
    final result = await service.search('ma', requireVisibleMovies: true);
    expect(result.items, hasLength(1));
    expect(result.items.single.streamUrl, 'https://example.test/film.m3u8');
    expect(result.items.single.originalObject, isA<Movie>());
    final permissive = await service.search('ma');
    expect(permissive.items.map((item) => item.id),
        containsAll(['hidden', 'unknown', '1']),);
    expect(await service.getHistory(), ['ma']);
    service.dispose();
    await fts.releaseCatalogReferences();
    await Hive.close();
    Hive.init(dir.path);
    final reopened = SearchService(
      api: ApiService(),
      tmdb: TmdbService(),
      tvmaze: TvmazeService(),
      fts: fts,
    );
    expect(await reopened.getHistory(), ['ma']);
    await reopened.clearHistory();
    expect(await reopened.getHistory(), isEmpty);
    reopened.dispose();
    final pending = Completer<SearchCatalogue?>();
    final disposed = SearchService(
      api: ApiService(),
      tmdb: TmdbService(),
      tvmaze: TvmazeService(),
      fts: fts,
      subscriptionId: 'account',
      loadCatalogue: () => pending.future,
    );
    final lateSearch = disposed.search('zo');
    disposed.dispose();
    pending.complete(const SearchCatalogue(movies: [
      MovieCompact(
          id: '2',
          title: 'Zombie',
          posterUrl: '',
          year: 2000,
          genre: '',
          rating: 0,
          categoryId: '',),
    ],),);
    expect((await lateSearch).items, isEmpty);
    await fts.releaseCatalogReferences();
    expect(await fts.search(query: 'zo'), isEmpty);
    await Hive.close();
    await dir.delete(recursive: true);
  });
}
