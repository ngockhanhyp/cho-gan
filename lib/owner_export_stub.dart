import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:csv/csv.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';

const _maxBytes = 5 * 1024 * 1024;
const _limit = FormatException('Tối đa 5 MB, 50 dòng dữ liệu và 41 cột.');

Future<bool> downloadOwnerCsv(String filename, String content) async =>
    await FilePicker.saveFile(
      fileName: filename,
      bytes: utf8.encode(content),
      mimeType: 'text/csv',
    ) !=
    null;

Future<String> readOwnerSheet(String clientId, String url) async =>
    throw const FormatException(
      'Hãy tải bảng riêng tư về máy dạng XLSX rồi chọn tệp.',
    );

Future<String> readOwnerWorkbook() async {
  final files = await FilePicker.pickFiles(
    type: FileType.custom,
    allowedExtensions: ['csv', 'xlsx'],
  );
  if (files.isEmpty) return '';
  final file = files.single;
  if ((await file.length() ?? 0) > _maxBytes) throw _limit;
  final bytes = await file.readAsBytes();
  return compute(
    file.extension?.toLowerCase() == 'xlsx' ? decodeOwnerXlsx : decodeOwnerCsv,
    bytes,
  );
}

Uri sheetCsvUrl(String link) {
  final uri = Uri.parse(link);
  final id = RegExp(r'^/spreadsheets/d/([a-zA-Z0-9_-]+)(?:/|$)')
      .firstMatch(uri.path)?[1];
  final gid =
      Uri.splitQueryString(uri.fragment)['gid'] ?? uri.queryParameters['gid'];
  if (uri.scheme != 'https' ||
      uri.host != 'docs.google.com' ||
      id == null ||
      (gid != null && !RegExp(r'^\d+$').hasMatch(gid))) {
    throw const FormatException('Link Google Sheets không hợp lệ.');
  }
  return Uri.https('docs.google.com', '/spreadsheets/d/$id/export', {
    'format': 'csv',
    'gid': ?gid,
  });
}

Future<String> readPublicOwnerSheet(String url) async {
  final client = http.Client();
  try {
    final response = await client
        .send(http.Request('GET', sheetCsvUrl(url)))
        .timeout(const Duration(seconds: 15));
    if (response.statusCode != 200 ||
        response.headers['content-type']?.startsWith('text/csv') != true) {
      throw const FormatException(
        'Không đọc được bảng. Bạn có thể tải về dạng XLSX rồi chọn tệp.',
      );
    }
    final bytes = BytesBuilder();
    await for (final chunk in response.stream.timeout(
      const Duration(seconds: 15),
    )) {
      if (bytes.length + chunk.length > _maxBytes) throw _limit;
      bytes.add(chunk);
    }
    return await compute(decodeOwnerCsv, bytes.takeBytes());
  } finally {
    client.close();
  }
}

String decodeOwnerCsv(Uint8List bytes) {
  if (bytes.length > _maxBytes) throw _limit;
  final rows = csv.decode(utf8.decode(bytes));
  if (rows.length > 51 || rows.any((r) => r.length > 41)) throw _limit;
  return jsonEncode(rows);
}

// Read the first worksheet in workbook order. Never evaluate formulas or
// follow external workbook references. Preserve IMAGE URLs and hyperlinks.
String decodeOwnerXlsx(Uint8List bytes) {
  if (bytes.length > _maxBytes) throw _limit;
  final book = ZipDecoder().decodeBytes(bytes);
  XmlDocument? part(String name) {
    final file = book.findFile(name);
    if (file == null) return null;
    if (file.size > 8 * 1024 * 1024) throw _limit;
    final body = utf8.decode(file.content);
    if (body.contains('<!DOCTYPE')) {
      throw const FormatException('Tệp Excel không hợp lệ.');
    }
    return XmlDocument.parse(body);
  }

  Map<String, String> links(String name) => {
    for (final r
        in part(name)?.findAllElements('Relationship') ?? <XmlElement>[])
      r.getAttribute('Id')!: r.getAttribute('Target')!,
  };
  final first = part('xl/workbook.xml')!.findAllElements('sheet').first;
  final target = links(
    'xl/_rels/workbook.xml.rels',
  )[first.getAttribute('r:id')]!;
  final path = Uri.parse('xl/workbook.xml')
      .resolve(target)
      .path
      .replaceFirst(RegExp('^/'), '');
  final sheet = part(path)!;
  final slash = path.lastIndexOf('/') + 1;
  final urls = links(
    '${path.substring(0, slash)}_rels/${path.substring(slash)}.rels',
  );
  final byCell = {
    for (final link in sheet.findAllElements('hyperlink'))
      link.getAttribute('ref'): urls[link.getAttribute('r:id')],
  };
  final strings =
      part('xl/sharedStrings.xml')
          ?.findAllElements('si')
          .map((e) => e.innerText)
          .toList() ??
      [];
  final rows = <List<String>>[];
  final address = RegExp(r'^([A-Z]{1,3})([0-9]+)$');
  for (final cell in sheet.findAllElements('c')) {
    final ref = cell.getAttribute('r')!;
    final pos = address.firstMatch(ref)!;
    final row = int.parse(pos[2]!);
    final col = pos[1]!.codeUnits.fold<int>(0, (n, c) => n * 26 + c - 64);
    if (row < 1 || row > 51 || col > 41) throw _limit;
    while (rows.length < row) {
      rows.add([]);
    }
    final values = rows[row - 1];
    while (values.length < col) {
      values.add('');
    }
    final value = cell.getElement('v')?.innerText ?? '';
    final formula = cell.getElement('f')?.innerText ?? '';
    final image = RegExp(
      r'^(?:_xlfn\.)?IMAGE\("([^"]+)"',
      caseSensitive: false,
    ).firstMatch(formula)?[1];
    values[col - 1] =
        image ??
        byCell[ref] ??
        switch (cell.getAttribute('t')) {
          's' => strings[int.parse(value)],
          'inlineStr' => cell.getElement('is')?.innerText ?? '',
          _ => value,
        };
  }
  return jsonEncode(rows);
}
