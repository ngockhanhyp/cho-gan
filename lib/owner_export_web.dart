import 'dart:js_interop';

import 'package:web/web.dart' as web;

@JS('passyCreateOwnerSheet')
external JSPromise<JSString> _createSheet(JSString clientId, JSString title, JSString rows);

Future<String> createOwnerSheet(String clientId, String title, String rows) async =>
    (await _createSheet(clientId.toJS, title.toJS, rows.toJS).toDart).toDart;

Future<bool> downloadOwnerCsv(String filename, String content) async {
  final blob = web.Blob([content.toJS].toJS, web.BlobPropertyBag(type: 'text/csv;charset=utf-8'));
  final url = web.URL.createObjectURL(blob);
  final link = web.HTMLAnchorElement()
    ..href = url
    ..download = filename;
  web.document.body?.appendChild(link);
  link.click();
  link.remove();
  Future<void>.delayed(const Duration(seconds: 5), () => web.URL.revokeObjectURL(url));
  return true;
}

@JS('passyReadOwnerWorkbook')
external JSPromise<JSString> _readWorkbook();

@JS('passyReadOwnerSheet')
external JSPromise<JSString> _readSheet(JSString clientId, JSString url);

Future<String> readOwnerWorkbook() async => (await _readWorkbook().toDart).toDart;

Future<String> readOwnerSheet(String clientId, String url) async =>
    (await _readSheet(clientId.toJS, url.toJS).toDart).toDart;

@JS('passyReadPublicOwnerSheet')
external JSPromise<JSString> _readPublicSheet(JSString url);

Future<String> readPublicOwnerSheet(String url) async =>
    (await _readPublicSheet(url.toJS).toDart).toDart;
