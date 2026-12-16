import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:cho_gan/google_map_stub.dart';
import 'package:cho_gan/owner_export_stub.dart';
import 'package:cho_gan/listing_video_stub.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'Preserve Vietnamese, leading zeros and quoted fields in exported CSV',
    () {
      final rows = jsonDecode(
        decodeOwnerCsv(utf8.encode('\uFEFFTên,Giá\r\n"Ghế, gỗ",0123\r\n')),
      );
      expect(rows, [
        ['Tên', 'Giá'],
        ['Ghế, gỗ', '0123'],
      ]);
    },
  );
  test('Reject excessive rows and columns before preview', () {
    for (final text in [
      List.filled(52, 'a,b').join('\n'),
      List.filled(42, 'a').join(','),
    ]) {
      expect(() => decodeOwnerCsv(utf8.encode(text)), throwsFormatException);
    }
  });
  test('Only request a public CSV from Google Sheets, preserving the tab', () {
    expect(
      sheetCsvUrl('https://docs.google.com/spreadsheets/d/a-b/edit#gid=41')
          .toString(),
      'https://docs.google.com/spreadsheets/d/a-b/export?format=csv&gid=41',
    );
    for (final url in [
      'https://example.org/spreadsheets/d/123',
      'https://docs.google.com/spreadsheets/d/abc#gid=wrong',
    ]) {
      expect(() => sheetCsvUrl(url), throwsFormatException);
    }
  });
  test('Excel import follows first sheet order and keeps sparse cells and photo URLs', () {
    final book = Archive();
    void add(String name, String text) =>
        book.addFile(ArchiveFile.string('xl/$name', text));
    add(
      'workbook.xml',
      '<workbook xmlns:r="urn:rel"><sheet r:id="r2"/></workbook>',
    );
    add(
      '_rels/workbook.xml.rels',
      '<Relationships><Relationship Id="r2" Target="worksheets/sheet2.xml"/></Relationships>',
    );
    add('sharedStrings.xml', '<sst><si><t>Tên</t></si></sst>');
    add(
      'worksheets/sheet2.xml',
      '<worksheet><row><c r="A1" t="s"><v>0</v></c></row><row><c r="A2" t="inlineStr"><is><t>Bàn</t></is></c><c r="C2"><f>IMAGE("https://example.org/table.jpg")</f></c></row></worksheet>',
    );
    expect(
      jsonDecode(
        decodeOwnerXlsx(Uint8List.fromList(ZipEncoder().encode(book))),
      ),
      [
        ['Tên'],
        ['Bàn', '', 'https://example.org/table.jpg'],
      ],
    );
  });
  testWidgets('Maps stay usable without native map keys', (tester) async {
    if (interactiveMapEnabled) return;
    await tester.pumpWidget(
      GoogleListingsMap(
        lat: 10,
        lng: 106,
        zoom: 13,
        points: '[]',
        onGroup: (_) {},
        onMove: (_, _) {},
        fallback: const SizedBox(key: ValueKey('fallback')),
      ),
    );
    expect(find.byKey(const ValueKey('fallback')), findsOneWidget);
  });
  testWidgets('Android poster returns cover or allows a separate photo', (
    tester,
  ) async {
    const channel = MethodChannel('passy/video');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      channel,
      (call) async =>
          call.method == 'poster' ? Uint8List.fromList([1, 2]) : null,
    );
    expect(await listingVideoPoster(Uint8List(1), 'video/mp4'), [1, 2]);
    messenger.setMockMethodCallHandler(channel, (call) async => null);
    expect(await listingVideoPoster(Uint8List(1), 'video/mp4'), isNull);
  });
}
