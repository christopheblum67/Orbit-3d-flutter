import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:orbit_3d_flutter/services/tmdb_service.dart';

class _CountingAdapter implements HttpClientAdapter {
  int requests = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests++;
    return ResponseBody.fromString(
      '{"results": []}',
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late Directory directory;
  late _CountingAdapter adapter;
  late TmdbService tmdb;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('tmdb_negative_cache');
    Hive.init(directory.path);
    await Hive.openBox<dynamic>('metadata_cache');
    adapter = _CountingAdapter();
    tmdb = TmdbService(
      keyResolver: () => 'key',
      dio: Dio()..httpClientAdapter = adapter,
    );
  });

  tearDown(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  test('un titre introuvable sur TMDB n\'est pas recherché deux fois',
      () async {
    expect(await tmdb.searchMovieLight('Titre sans équivalent', year: 2020),
        isNull,);
    expect(adapter.requests, 1);

    expect(await tmdb.searchMovieLight('Titre sans équivalent', year: 2020),
        isNull,);
    expect(adapter.requests, 1);

    // Un autre titre reste cherché normalement.
    expect(await tmdb.searchMovieLight('Un autre titre', year: 2020), isNull);
    expect(adapter.requests, 2);
  });

  test('même cache négatif pour les séries', () async {
    expect(await tmdb.searchTvLight('Série sans équivalent', year: 2019),
        isNull,);
    expect(await tmdb.searchTvLight('Série sans équivalent', year: 2019),
        isNull,);
    expect(adapter.requests, 1);
  });
}
