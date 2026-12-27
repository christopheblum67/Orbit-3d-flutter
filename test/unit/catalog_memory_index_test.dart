import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_3d_flutter/services/catalog_db.dart';
import 'package:orbit_3d_flutter/services/catalog_memory_index.dart';

const _f = '\u001f';
const _r = '\u001e';

String _record(
  String id,
  String key, {
  int added = 0,
  String rating = '5.0',
  int year = 2000,
  int adult = 0,
  int violent = 0,
}) =>
    [id, key, '$added', rating, '$year', '$adult', '$violent'].join(_f);

void main() {
  group('CatalogMemoryIndex.fromPacked', () {
    test('lit une ligne par catégorie et applique filtre et tri', () async {
      final index = await CatalogMemoryIndex.fromPacked(
        [
          {
            'c': 'c1',
            'p': [
              _record('1', 'bravo\u0001drame', added: 20),
              _record('2', 'alpha\u0001action', added: 30),
            ].join(_r),
          },
          {
            'c': 'c2',
            'p': _record('3', 'charlie\u0001drame', added: 10, adult: 1),
          },
          {'c': 'c3', 'p': ''},
        ],
        revision: 7,
      );

      expect(index.length, 3);
      expect(index.revision, 7);
      List<String> ids(CatalogFilter filter, CatalogSort sort) =>
          index.pageIds(filter, sort, limit: 10);

      expect(ids(const CatalogFilter(), CatalogSort.title), ['2', '1', '3']);
      expect(ids(const CatalogFilter(), CatalogSort.recentlyAdded),
          ['2', '1', '3'],);
      expect(ids(const CatalogFilter(query: 'drame'), CatalogSort.title),
          ['1', '3'],);
      expect(ids(const CatalogFilter(categoryId: 'c2'), CatalogSort.title),
          ['3'],);
      expect(
        ids(const CatalogFilter(hideAdultContent: true), CatalogSort.title),
        ['2', '1'],
      );
    });

    test('une ligne mal formée est refusée (repli sur SQL)', () {
      expect(
        CatalogMemoryIndex.fromPacked(
          [
            {'c': 'c1', 'p': '1${_f}seulement deux champs'},
          ],
          revision: 1,
        ),
        throwsFormatException,
      );
    });

    test('cède la main régulièrement sur un grand catalogue', () async {
      final rows = [
        for (var i = 0; i < 25; i++) _record('$i', 'titre $i\u0001x'),
      ].join(_r);
      var ticks = 0;
      final done = CatalogMemoryIndex.fromPacked(
        [
          {'c': 'c', 'p': rows},
        ],
        revision: 1,
        yieldEvery: 5,
      );
      // Chaque cession laisse passer un tour de la file d'événements.
      Future<void>.delayed(Duration.zero).then((_) => ticks++);
      final index = await done;

      expect(index.length, 25);
      expect(ticks, 1);
    });
  });
}
