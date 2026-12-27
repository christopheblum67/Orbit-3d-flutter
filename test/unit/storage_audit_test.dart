import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_3d_flutter/core/utils/storage_audit.dart';

void main() {
  late Directory root;

  setUp(() => root = Directory.systemTemp.createTempSync('storage_audit'));
  tearDown(() => root.deleteSync(recursive: true));

  void write(String path, int bytes) {
    final file = File('${root.path}/$path')..createSync(recursive: true);
    file.writeAsBytesSync(List.filled(bytes, 1));
  }

  test('classe les dossiers et les fichiers par taille décroissante', () async {
    const mib = 1024 * 1024;
    write('databases/catalog.db', 6 * mib);
    write('files/catalog_cache/vod.json', 3 * mib);
    write('files/catalog_cache/series.json', 3 * mib);
    write('cache/small.bin', 1024);

    final lines = await StorageAudit.describe(root);

    expect(lines.first, startsWith('STORAGE tree 12.0 Mo 4 fichiers'));
    final folders = [
      for (final l in lines)
        if (l.startsWith('STORAGE tree') && !l.contains(root.path))
          l.split(' ').last,
    ];
    // « files » (6 Mo cumulés) et « databases » (6 Mo) dépassent le seuil de
    // 5 Mo, « cache » (1 Ko) non ; un sous-dossier est listé sous son parent.
    expect(folders, containsAll(['databases', 'files', 'files/catalog_cache']));
    expect(folders, isNot(contains('cache')));
    final files = [
      for (final l in lines)
        if (l.startsWith('STORAGE file')) l,
    ];
    expect(files, hasLength(1));
    expect(files.single, endsWith('databases${Platform.pathSeparator}catalog.db'));
  });

  test('un dossier absent ne lève pas', () async {
    final lines = await StorageAudit.describe(Directory('${root.path}/absent'));
    expect(lines.single, startsWith('STORAGE tree 0.0 Mo 0 fichiers'));
  });
}
