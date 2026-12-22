import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:orbit_3d_flutter/services/metadata_cache_box.dart';

void main() {
  late Directory directory;
  const now = 1000 * 24 * 3600 * 1000;
  const hour = 3600 * 1000;
  const day = 24 * hour;

  Map<String, Object?> entry(int ageMs, {Map<String, Object?>? data}) => {
        'data': data ?? {'id': 1},
        'fetchedAt': now - ageMs,
      };

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('metadata_cache_box');
    Hive.init(directory.path);
  });

  tearDown(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  test('élague les entrées dont la durée de vie est dépassée', () async {
    final box = await Hive.openBox<dynamic>(MetadataCacheBox.name);
    await box.putAll({
      'tmdb:grid:frais:2020': entry(10 * day),
      'tmdb:grid:vieux:2020': entry(31 * day),
      'tmdb:gridTv:vide-recent:2020': entry(3 * day, data: {}),
      'tmdb:gridTv:vide-vieux:2020': entry(8 * day, data: {}),
      'tmdb:movie:42': entry(2 * hour),
      'tmdb:movie:43': entry(25 * hour),
      'omdb:imdb:tt1': entry(30 * hour),
      'sans-date': {'data': 1},
      'pas-une-map': 'texte',
    });

    expect(await MetadataCacheBox.prune(box, nowMs: now), 4);

    expect(
      box.keys.toSet(),
      {
        'tmdb:grid:frais:2020',
        'tmdb:gridTv:vide-recent:2020',
        'tmdb:movie:42',
        'sans-date',
        'pas-une-map',
      },
    );
  });

  test('élagage massif : la boîte reste utilisable après compactage', () async {
    final box = await Hive.openBox<dynamic>(MetadataCacheBox.name);
    await box.putAll({
      for (var i = 0; i < 450; i++) 'tmdb:movie:$i': entry(2 * day),
      'tmdb:movie:garde': entry(hour),
    });

    expect(await MetadataCacheBox.prune(box, nowMs: now), 450);
    expect(box.keys, ['tmdb:movie:garde']);

    await box.put('tmdb:movie:nouveau', entry(0));
    expect(box.length, 2);
  });

  test('une seule ouverture partagée, et réouverture après fermeture',
      () async {
    final first = await MetadataCacheBox.open();
    final second = await MetadataCacheBox.open();
    expect(first, isNotNull);
    expect(identical(first, second), isTrue);

    await Hive.close();
    Hive.init(directory.path);
    final reopened = await MetadataCacheBox.open();
    expect(reopened, isNotNull);
    expect(reopened!.isOpen, isTrue);
  });
}
