import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_3d_flutter/services/conditional_xmltv_cache.dart';
import 'package:orbit_3d_flutter/services/xmltv_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('XML encoding takes precedence and a 304 reuses the parsed body',
      () async {
    final directory = await Directory.systemTemp.createTemp('xmltv-service-');
    addTearDown(() => directory.delete(recursive: true));
    final cache = ConditionalXmltvCache(directory: () async => directory);
    final requests = <Options>[];
    final body = Uint8List.fromList(latin1.encode(
      '<?xml version="1.0" encoding="ISO-8859-1"?>'
      '<tv><programme channel="fr" start="20261109070000 +0100" '
      'stop="20261109080000 +0100"><title>Émission</title>'
      '</programme></tv>',
    ),);
    final service = XmltvService(
      cache: cache,
      get: (url, {options}) async {
        requests.add(options!);
        final first = requests.length == 1;
        return Response<dynamic>(
          requestOptions: RequestOptions(path: url),
          statusCode: first ? 200 : 304,
          data: first ? body : null,
          headers: Headers.fromMap(first
              ? {
                  'content-type': ['text/xml; charset=utf-8'],
                  'etag': ['"guide"'],
                }
              : {},),
        );
      },
    );
    expect((await service.fetch('https://example.test/guide')).single.title,
        'Émission',);
    expect((await service.fetch('https://example.test/guide')).single.title,
        'Émission',);
    expect(requests[0].responseType, ResponseType.stream);
    expect(requests[0].validateStatus!(304), isTrue);
    expect(requests[1].headers, {'If-None-Match': '"guide"'});
  });

  test('streams gzip and filters before retaining programmes, including 304',
      () async {
    final directory = await Directory.systemTemp.createTemp('xmltv-stream-');
    addTearDown(() => directory.delete(recursive: true));
    final cache = ConditionalXmltvCache(directory: () async => directory);
    final xml = '''
<tv>
<programme channel=" Other " start="20261130060000 +0000" stop="20261130070000 +0000"><title>Other</title></programme>
<programme channel="  FR  ONE " start="20261130060000 +0000" stop="20261130070000 +0000"><title lang="fr">Café &amp; thé</title><desc><![CDATA[Résumé]]></desc></programme>
<programme channel="fr one" start="20261201060000 +0000" stop="20261201070000 +0000"><title>Later</title></programme>
</tv>''';
    final compressed = gzip.encode(utf8.encode(xml));
    var calls = 0;
    final service = XmltvService(
      cache: cache,
      get: (url, {options}) async {
        calls++;
        if (calls == 2) {
          expect(options!.headers, {'If-None-Match': '"v1"'});
        }
        return Response<dynamic>(
          requestOptions: RequestOptions(path: url),
          statusCode: calls == 1 ? 200 : 304,
          data: calls == 1
              ? ResponseBody(
                  Stream.fromIterable([
                    for (var i = 0; i < compressed.length; i += 7)
                      Uint8List.fromList(compressed.sublist(
                          i, (i + 7).clamp(0, compressed.length),),),
                  ]),
                  200,
                )
              : ResponseBody(const Stream<Uint8List>.empty(), 304),
          headers: Headers.fromMap(calls == 1
              ? {
                  'etag': ['"v1"'],
                  'content-type': ['application/xml'],
                }
              : {},),
        );
      },
    );
    for (var i = 0; i < 2; i++) {
      final result = await service.fetch(
        'https://example.test/gzip',
        channels: {'fr one'},
        windowStart: DateTime.utc(2026, 11, 30),
        horizon: DateTime.utc(2026, 12, 1),
      );
      expect(result, hasLength(1));
      expect(result.single.title, 'Café & thé');
      expect(result.single.description, 'Résumé');
    }
    expect(calls, 2);
  });

  test('drains an unexpected streamed response before reporting an error',
      () async {
    final directory = await Directory.systemTemp.createTemp('xmltv-status-');
    addTearDown(() => directory.delete(recursive: true));
    var drained = false;
    Stream<Uint8List> responseBody() async* {
      try {
        yield Uint8List(0);
      } finally {
        drained = true;
      }
    }

    final service = XmltvService(
      cache: ConditionalXmltvCache(directory: () async => directory),
      get: (url, {options}) async => Response<dynamic>(
        requestOptions: RequestOptions(path: url),
        statusCode: 204,
        data: ResponseBody(responseBody(), 204),
      ),
    );
    await expectLater(
      service.fetch('https://example.test/empty'),
      throwsStateError,
    );
    expect(drained, isTrue);
    expect(await directory.list().toList(), isEmpty);
  });
}
