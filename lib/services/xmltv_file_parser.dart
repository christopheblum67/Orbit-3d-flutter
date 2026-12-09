import 'dart:convert';
import 'dart:io';

import 'package:orbit_3d_flutter/models/epg_program.dart';
import 'package:orbit_3d_flutter/services/stream_helpers.dart';
import 'package:xml/xml_events.dart';

typedef XmltvFileInput = ({
  String path,
  String? contentType,
  Set<String>? channels,
  DateTime? windowStart,
  DateTime? horizon,
});

Future<List<EPGProgram>> parseXmltvFile(XmltvFileInput input) async {
  final file = File(input.path);
  final prefix = await file.openRead(0, 2).expand((bytes) => bytes).toList();
  final compressed =
      prefix.length == 2 && prefix[0] == 0x1f && prefix[1] == 0x8b;
  Stream<List<int>> bytes() =>
      compressed ? file.openRead().transform(gzip.decoder) : file.openRead();

  final head = <int>[];
  await for (final chunk in bytes()) {
    head.addAll(chunk.take(4096 - head.length));
    if (head.length >= 4096) break;
  }
  final declaration = latin1.decode(head, allowInvalid: true);
  final encoding = RegExp(
        r'''encoding\s*=\s*['"]([A-Za-z0-9_.-]+)['"]''',
        caseSensitive: false,
      ).firstMatch(declaration)?.group(1)?.toLowerCase() ??
      RegExp('charset=([A-Za-z0-9_.-]+)', caseSensitive: false)
          .firstMatch(input.contentType ?? '')
          ?.group(1)
          ?.toLowerCase();
  final latin = encoding == 'iso-8859-1' ||
      encoding == 'iso8859-1' ||
      encoding == 'latin1' ||
      encoding == 'windows-1252' ||
      encoding == 'cp1252';
  try {
    return await _parse(bytes(), latin ? latin1.decoder : utf8.decoder, input);
  } on FormatException {
    if (latin) rethrow;
    return _parse(bytes(), latin1.decoder, input);
  }
}

Future<List<EPGProgram>> _parse(
  Stream<List<int>> bytes,
  Converter<List<int>, String> decoder,
  XmltvFileInput input,
) async {
  final programs = <EPGProgram>[];
  var rootSeen = false;
  String? channel;
  DateTime? start;
  DateTime? end;
  String? currentField;
  String? title;
  String? description;
  StringBuffer? text;

  await for (final events in bytes.transform(decoder).toXmlEvents(
        validateDocument: true,
        validateNesting: true,
      )) {
    for (final event in events) {
      if (event is XmlStartElementEvent) {
        if (!rootSeen) {
          if (event.name != 'tv') {
            throw const FormatException('Invalid XMLTV root');
          }
          rootSeen = true;
        }
        if (event.name == 'programme') {
          final attrs = {
            for (final attr in event.attributes) attr.name: attr.value,
          };
          final key = attrs['channel'] ?? '';
          final normalized =
              key.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
          final from = parseXmltvDate(attrs['start'] ?? '');
          final until = parseXmltvDate(attrs['stop'] ?? '');
          final allowed = input.channels;
          if (key.isNotEmpty &&
              from != null &&
              until != null &&
              (allowed == null ||
                  allowed.isEmpty ||
                  allowed.contains(normalized)) &&
              (input.windowStart == null ||
                  until.isAfter(input.windowStart!)) &&
              (input.horizon == null || until.isBefore(input.horizon!))) {
            channel = key;
            start = from;
            end = until;
            title = null;
            description = null;
          } else {
            channel = null;
          }
        } else if (channel != null &&
            ((event.name == 'title' && title == null) ||
                (event.name == 'desc' && description == null))) {
          currentField = event.name;
          text = StringBuffer();
        }
        if (event.isSelfClosing && event.name == currentField) {
          if (currentField == 'title') title = '';
          if (currentField == 'desc') description = '';
          currentField = null;
          text = null;
        }
      } else if (event is XmlTextEvent && text != null) {
        text.write(event.value);
      } else if (event is XmlCDATAEvent && text != null) {
        text.write(event.value);
      } else if (event is XmlEndElementEvent) {
        if (event.name == currentField) {
          final value = text.toString().trim();
          if (currentField == 'title') title = value;
          if (currentField == 'desc') description = value;
          currentField = null;
          text = null;
        }
        if (event.name == 'programme' && channel != null) {
          programs.add(EPGProgram(
            channelId: channel,
            title: title ?? '',
            description: description ?? '',
            start: start!,
            end: end!,
          ),);
          channel = null;
        }
      }
    }
  }
  if (!rootSeen) throw const FormatException('Invalid XMLTV document');
  programs.sort((a, b) => a.start.compareTo(b.start));
  return programs;
}
