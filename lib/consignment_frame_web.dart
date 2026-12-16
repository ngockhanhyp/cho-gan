import 'dart:convert';
import 'dart:js_interop';

import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

import 'consignment_frame_stub.dart' show ConsignmentMessage;

Widget consignmentFrame(ConsignmentMessage onMessage, {required bool protectingSubmission, required VoidCallback onUnavailable}) =>
    _ConsignmentFrame(onMessage: onMessage, protectingSubmission: protectingSubmission);

class _ConsignmentFrame extends StatefulWidget {
  const _ConsignmentFrame({required this.onMessage, required this.protectingSubmission});
  final ConsignmentMessage onMessage;
  final bool protectingSubmission;

  @override
  State<_ConsignmentFrame> createState() => _ConsignmentFrameState();
}

class _ConsignmentFrameState extends State<_ConsignmentFrame> {
  web.HTMLIFrameElement? frame;
  final origin = Uri.base.origin;
  late final JSFunction listener = ((web.MessageEvent event) {
    handle(event);
  }).toJS;

  late final JSFunction beforeUnload = ((web.Event event) {
    if (widget.protectingSubmission) event.preventDefault();
  }).toJS;

  @override
  void initState() {
    super.initState();
    web.window.addEventListener('message', listener);
    web.window.addEventListener('beforeunload', beforeUnload);
  }

  Future<void> handle(web.MessageEvent event) async {
    final source = frame?.contentWindow;
    final data = event.data;
    if (source == null || event.origin != origin || !event.source.strictEquals(source).toDart ||
        data == null || !data.typeofEquals('string')) {
      return;
    }
    final raw = (data as JSString).toDart;
    if (raw.length > 43 * 1024 * 1024) return;
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return;
    }
    if (decoded is! Map<String, dynamic> ||
        decoded['channel'] != 'passy-consignment' ||
        decoded['id'] is! int) {
      return;
    }
    final message = decoded;
    void reply(Map<String, dynamic> payload) {
      if (!mounted || !(frame?.contentWindow).strictEquals(source).toDart) return;
      source.postMessage(jsonEncode({
        'channel': 'passy-consignment',
        'id': message['id'],
        ...payload,
      }).toJS, origin.toJS);
    }

    final result = await widget.onMessage(message, (sent, total) {
      reply({'progress': {'sent': sent, 'total': total}});
    });
    reply(result);
  }

  @override
  void dispose() {
    web.window.removeEventListener('message', listener);
    web.window.removeEventListener('beforeunload', beforeUnload);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => HtmlElementView.fromTagName(
    tagName: 'iframe',
    onElementCreated: (element) {
      frame = (element as web.HTMLIFrameElement)
        ..title = 'Ký gửi tại Passy'
        ..src = Uri.base.resolve('ky-gui-dem-mua/?form=live').toString()
        ..style.border = '0'
        ..style.width = '100%'
        ..style.height = '100%';
    },
  );
}
