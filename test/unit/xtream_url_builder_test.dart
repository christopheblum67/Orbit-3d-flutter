import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_3d_flutter/services/xtream_url_builder.dart';

void main() {
  group('trimBaseUrl', () {
    test('removes trailing slashes and player_api.php', () {
      expect(XtreamUrlBuilder.trimBaseUrl(' http://h:80/// '), 'http://h:80');
      expect(
        XtreamUrlBuilder.trimBaseUrl('http://h:80/Player_API.php'),
        'http://h:80',
      );
    });
  });

  group('buildStreamUrl', () {
    test('live streams have no media type segment', () {
      expect(
        XtreamUrlBuilder.buildStreamUrl('http://h:8080', 'u', 'p', '12'),
        'http://h:8080/u/p/12',
      );
    });

    test('movies and series use their type, extension only when asked', () {
      expect(
        XtreamUrlBuilder.buildStreamUrl('http://h', 'u', 'p', '5',
            type: 'movie',),
        'http://h/movie/u/p/5',
      );
      expect(
        XtreamUrlBuilder.buildStreamUrl('http://h', 'u', 'p', '5',
            type: 'series', withExtension: true, extension: '.MKV',),
        'http://h/series/u/p/5.mkv',
      );
      expect(
        XtreamUrlBuilder.buildStreamUrl('http://h', 'u', 'p', '5',
            type: 'movie', withExtension: true,),
        'http://h/movie/u/p/5.mp4',
      );
    });

    test('returns an empty string without stream id', () {
      expect(XtreamUrlBuilder.buildStreamUrl('http://h', 'u', 'p', null), '');
      expect(XtreamUrlBuilder.buildStreamUrl('http://h', 'u', 'p', ''), '');
    });

    test('keeps a base path and encodes special characters in credentials', () {
      final url =
          XtreamUrlBuilder.buildStreamUrl('http://h/panel/', 'u s', 'p/w', '1');
      expect(url, 'http://h/panel/u%20s/p%2Fw/1');
      expect(Uri.parse(url).pathSegments, ['panel', 'u s', 'p/w', '1']);
    });
  });

  group('buildTimeshiftUrl', () {
    test('uses a minute duration, at least one minute', () {
      final url = XtreamUrlBuilder.buildTimeshiftUrl(
        'http://h',
        'u',
        'p',
        '9',
        start: 1700000000,
        end: 1700000000 + 90,
      );
      final segments = Uri.parse(url).pathSegments;
      expect(segments.sublist(0, 4), ['timeshift', 'u', 'p', '2']);
      expect(segments.last, '9.ts');
    });
  });
}
