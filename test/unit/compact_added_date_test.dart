import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_3d_flutter/models/movie_compact.dart';
import 'package:orbit_3d_flutter/models/series_compact.dart';

void main() {
  Map<String, dynamic> json(Object? added) => {
        'stream_id': 1,
        'series_id': 1,
        'name': 'Titre',
        'added': added,
      };

  test('une date "added" invalide ne fait pas échouer le parsing', () {
    expect(MovieCompact.fromJson(json('abc')).addedDate, isNull);
    expect(SeriesCompact.fromJson(json('')).addedDate, isNull);
  });

  test('une date "added" valide est lue en secondes', () {
    expect(
      MovieCompact.fromJson(json('1700000000')).addedDate,
      DateTime.fromMillisecondsSinceEpoch(1700000000 * 1000),
    );
    expect(
      SeriesCompact.fromJson(json(1700000000)).addedDate,
      DateTime.fromMillisecondsSinceEpoch(1700000000 * 1000),
    );
  });
}
