import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_3d_flutter/models/movie.dart';

void main() {
  group('Movie.fromMap', () {
    test('parses a movie from a real Xtream API list item (name key)', () {
      final movie = Movie.fromMap({
        'num': 1,
        'name': 'Infinite',
        'stream_id': 42,
        'stream_icon': 'https://cdn.example.com/poster.jpg',
        'rating': 7.2,
        'container_extension': 'mp4',
      });

      expect(movie.id, '42');
      expect(movie.title, 'Infinite');
      expect(movie.posterUrl, 'https://cdn.example.com/poster.jpg');
      expect(movie.rating, 7.2);
      expect(movie.containerExtension, 'mp4');
    });

    test('falls back to title key when the list-style name is absent', () {
      final movie = Movie.fromMap({
        'id': 99,
        'title': 'Une action',
        'year': 2020,
      });

      expect(movie.id, '99');
      expect(movie.title, 'Une action');
      expect(movie.year, 2020);
    });

    test('catalogue entries share empty credits without losing populated ones',
        () {
      final first = Movie.fromMap({'stream_id': 1});
      final second = Movie.fromMap({'stream_id': 2});
      final detailed = Movie.fromMap({
        'stream_id': 3,
        'cast': [
          {'name': 'Alice'},
        ],
        'crew': [
          {'name': 'Bob', 'department': 'Directing'},
        ],
      });

      expect(identical(first.cast, second.cast), isTrue);
      expect(identical(first.crew, second.crew), isTrue);
      expect(detailed.cast.single.name, 'Alice');
      expect(detailed.crew.single.name, 'Bob');
    });
  });
}
