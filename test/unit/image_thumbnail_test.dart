import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_3d_flutter/core/utils/image_cache_config.dart';
import 'package:orbit_3d_flutter/core/utils/poster_prefetcher.dart';
import 'package:orbit_3d_flutter/core/widgets/media_card.dart';

void main() {
  group('mediaCardPosterDecodeWidth', () {
    Future<int> decodeWidth(
      WidgetTester tester, {
      required double dpr,
      required double width,
    }) async {
      late int result;
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(size: Size(width, 800), devicePixelRatio: dpr),
          child: Builder(
            builder: (context) {
              result = mediaCardPosterDecodeWidth(context);
              return const SizedBox();
            },
          ),
        ),
      );
      return result;
    }

    testWidgets('un téléphone reste sous le seuil de la vignette', (tester) async {
      // Au-delà du seuil, la tuile demanderait l'image d'origine sous une autre
      // clé de cache que le préchargement.
      for (final dpr in [1.0, 2.0, 2.625, 3.0, 3.5, 4.0, 4.5]) {
        final width = await decodeWidth(tester, dpr: dpr, width: 400);
        expect(width, lessThanOrEqualTo(kThumbnailMaxDecodeWidth),
            reason: 'dpr $dpr',);
        // Une tuile fait au plus 125 dp : jamais moins de pixels que nécessaire.
        expect(width, greaterThanOrEqualTo((125 * dpr).floor()),
            reason: 'dpr $dpr',);
      }
    });

    testWidgets('la TV garde sa largeur de décodage', (tester) async {
      expect(await decodeWidth(tester, dpr: 2, width: 960), 320);
    });
  });

  group('thumbnailImageUrl', () {
    const base = 'https://image.tmdb.org/t/p';

    test('ramène les tailles TMDB surdimensionnées à w500', () {
      expect(thumbnailImageUrl('$base/original/a.jpg'), '$base/w500/a.jpg');
      expect(thumbnailImageUrl('$base/w780/a.jpg'), '$base/w500/a.jpg');
      expect(thumbnailImageUrl('$base/w1280/a.jpg'), '$base/w500/a.jpg');
      expect(
        thumbnailImageUrl('http://image.tmdb.org/t/p/w600_and_h900_bestv2/a.jpg?x=1'),
        'http://image.tmdb.org/t/p/w500/a.jpg?x=1',
      );
    });

    test('laisse intactes les tailles déjà petites et les autres hôtes', () {
      for (final url in [
        '$base/w185/a.jpg',
        '$base/w500/a.jpg',
        '$base/w500_and_h282_face/a.jpg',
        '$base/h632/a.jpg',
        'https://provider.example/poster.jpg',
        '',
      ]) {
        expect(thumbnailImageUrl(url), url);
      }
    });

    test('imageUrlForDecodeWidth ne réduit que les petits décodages', () {
      const original = 'https://image.tmdb.org/t/p/original/a.jpg';
      expect(imageUrlForDecodeWidth(original, 320), '$base/w500/a.jpg');
      expect(imageUrlForDecodeWidth(original, 640), '$base/w500/a.jpg');
      expect(imageUrlForDecodeWidth(original, 800), original);
      expect(imageUrlForDecodeWidth(original, null), original);
    });

    test('les tuiles TV téléchargent w342 sous la clé w500 déjà en cache', () {
      const original = 'https://image.tmdb.org/t/p/original/a.jpg';
      expect(imageFetchUrlForDecodeWidth(original, 320), '$base/w342/a.jpg');
      expect(imageFetchUrlForDecodeWidth('$base/w500/a.jpg?x=1', 320),
          '$base/w342/a.jpg?x=1',);
      // La clé reste celle des fichiers déjà téléchargés par les versions
      // précédentes : aucun retéléchargement des jaquettes en cache.
      expect(imageUrlForDecodeWidth(original, 320), '$base/w500/a.jpg');
    });

    test('w342 ne remplace pas les autres cas', () {
      const original = 'https://image.tmdb.org/t/p/original/a.jpg';
      expect(imageFetchUrlForDecodeWidth(original, 512), '$base/w500/a.jpg');
      expect(imageFetchUrlForDecodeWidth(original, 800), original);
      expect(imageFetchUrlForDecodeWidth(original, null), original);
      expect(imageFetchUrlForDecodeWidth('$base/w185/a.jpg', 320),
          '$base/w185/a.jpg',);
      const other = 'https://provider.example/p/w500/poster.jpg';
      expect(imageFetchUrlForDecodeWidth(other, 320), other);
    });
  });

  group('trimDirectoryToBytes', () {
    late Directory dir;

    setUp(() => dir = Directory.systemTemp.createTempSync('orbit_trim_'));
    tearDown(() => dir.deleteSync(recursive: true));

    File write(String name, int bytes, {required int minutesAgo}) {
      final file = File('${dir.path}${Platform.pathSeparator}$name')
        ..writeAsBytesSync(List.filled(bytes, 1));
      file.setLastModifiedSync(
        DateTime.now().subtract(Duration(minutes: minutesAgo)),
      );
      return file;
    }

    test('supprime les plus anciens jusqu\'à passer sous le budget', () async {
      final oldest = write('a.jpg', 100, minutesAgo: 30);
      final middle = write('b.jpg', 100, minutesAgo: 20);
      final newest = write('c.jpg', 100, minutesAgo: 10);

      final freed = await trimDirectoryToBytes(dir, 150);

      expect(freed, 200);
      expect(oldest.existsSync(), isFalse);
      expect(middle.existsSync(), isFalse);
      expect(newest.existsSync(), isTrue);
    });

    test('ne fait rien sous le budget', () async {
      final file = write('a.jpg', 100, minutesAgo: 30);
      expect(await trimDirectoryToBytes(dir, 100), 0);
      expect(file.existsSync(), isTrue);
    });

    test('épargne les fichiers de base et les téléchargements récents', () async {
      final db = write('cache.db', 500, minutesAgo: 60);
      final journal = write('cache.db-journal', 500, minutesAgo: 60);
      final recent = write('new.jpg', 500, minutesAgo: 0);
      final old = write('old.jpg', 500, minutesAgo: 60);

      final freed = await trimDirectoryToBytes(dir, 100);

      expect(freed, 500);
      expect(old.existsSync(), isFalse);
      expect(recent.existsSync(), isTrue);
      expect(db.existsSync(), isTrue);
      expect(journal.existsSync(), isTrue);

      await trimDirectoryToBytes(dir, 100, minAge: Duration.zero);
      expect(recent.existsSync(), isFalse);
    });

    test('un dossier absent n\'est pas une erreur', () async {
      final missing = Directory('${dir.path}${Platform.pathSeparator}none');
      expect(await trimDirectoryToBytes(missing, 0), 0);
    });
  });

  group('PosterPrefetcher', () {
    test('normalise les URL TMDB mais calcule les en-têtes sur l\'URL d\'origine', () async {
      final fetched = <String>[];
      final keys = <String>[];
      final headersSeenFor = <String>[];
      final prefetcher = PosterPrefetcher(
        fetch: (url, headers, key) async {
          fetched.add(url);
          keys.add(key);
        },
      );

      prefetcher.prefetch(
        const [
          'https://image.tmdb.org/t/p/original/a.jpg',
          'https://image.tmdb.org/t/p/w185/b.jpg',
        ],
        headersFor: (url) {
          headersSeenFor.add(url);
          return null;
        },
      );
      await Future<void>.delayed(Duration.zero);

      expect(fetched, [
        'https://image.tmdb.org/t/p/w500/a.jpg',
        'https://image.tmdb.org/t/p/w185/b.jpg',
      ]);
      expect(keys, fetched);
      expect(headersSeenFor.first, 'https://image.tmdb.org/t/p/original/a.jpg');
    });

    test('télécharge w342 sous la clé w500 pour les petites tuiles', () async {
      final fetched = <String>[];
      final keys = <String>[];
      final prefetcher = PosterPrefetcher(
        fetch: (url, headers, key) async {
          fetched.add(url);
          keys.add(key);
        },
      );

      prefetcher.prefetch(
        const ['https://image.tmdb.org/t/p/original/a.jpg'],
        decodeWidth: 320,
      );
      await Future<void>.delayed(Duration.zero);

      expect(fetched, ['https://image.tmdb.org/t/p/w342/a.jpg']);
      expect(keys, ['https://image.tmdb.org/t/p/w500/a.jpg']);
    });

    test('clé et URL identiques à celles de la tuile, pour toute largeur', () async {
      // Une clé différente de celle de `OrbitCachedImage` ferait télécharger la
      // même affiche deux fois : une fois en préchargement, une fois à l'écran.
      const urls = [
        'https://image.tmdb.org/t/p/original/a.jpg',
        'https://image.tmdb.org/t/p/w780/a.jpg',
        'https://image.tmdb.org/t/p/w500/a.jpg',
        'https://provider.example/poster.jpg',
      ];
      for (final url in urls) {
        for (var width = 64; width <= 1024; width += 64) {
          final fetched = <String>[];
          final keys = <String>[];
          final prefetcher = PosterPrefetcher(
            fetch: (u, headers, key) async {
              fetched.add(u);
              keys.add(key);
            },
          );
          prefetcher.prefetch([url], decodeWidth: width);
          await Future<void>.delayed(Duration.zero);

          expect(keys, [imageUrlForDecodeWidth(url, width)],
              reason: '$url @ $width',);
          expect(fetched, [imageFetchUrlForDecodeWidth(url, width)],
              reason: '$url @ $width',);
        }
      }
    });

    test('borne la concurrence', () async {
      var active = 0;
      var peak = 0;
      final prefetcher = PosterPrefetcher(
        maxConcurrent: 3,
        fetch: (url, headers, key) async {
          peak = peak < ++active ? active : peak;
          await Future<void>.delayed(const Duration(milliseconds: 5));
          active--;
        },
      );

      prefetcher.prefetch([for (var i = 0; i < 10; i++) 'https://x.test/$i.jpg']);
      await Future<void>.delayed(const Duration(milliseconds: 100));

      expect(peak, 3);
      expect(active, 0);
    });
  });
}
