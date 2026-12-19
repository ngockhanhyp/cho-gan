import "dart:convert";

import "package:flutter/gestures.dart";
import "package:flutter/foundation.dart";
import "package:image_picker/image_picker.dart";
import "package:url_launcher/url_launcher.dart";
import "package:webview_flutter/webview_flutter.dart";
import "package:webview_flutter_android/webview_flutter_android.dart";
import 'package:flutter/widgets.dart';
import 'error_report.dart';

typedef ConsignmentProgress = void Function(int sent, int total);

typedef ConsignmentMessage = Future<Map<String, dynamic>> Function(
  Map<String, dynamic> message,
  ConsignmentProgress progress,
);

Widget consignmentFrame(
  ConsignmentMessage onMessage, {
  required bool protectingSubmission,
  required VoidCallback onUnavailable,
}) => _Intake(onMessage, onUnavailable, protectingSubmission);

class _Intake extends StatefulWidget {
  const _Intake(this.send, this.unavailable, this.locked);
  final ConsignmentMessage send;
  final VoidCallback unavailable;
  final bool locked;
  @override
  State<_Intake> createState() => _IntakeState();
}

class _IntakeState extends State<_Intake> {
  WebViewController? view;
  @override
  void initState() {
    super.initState();
    start();
  }

  Future<void> start() async {
    try {
      final controller = WebViewController();
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      // Only the form packaged in this APK gets a bridge to the signed-in user.
      await controller.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            if (mounted && !widget.locked) {
              if (request.url.endsWith('/?app=1')) Navigator.maybePop(context);
              if (request.url.endsWith('/ky-gui-cau-chuyen/')) {
                launchUrl(Uri.parse('https://passy.id.vn/ky-gui-cau-chuyen/'));
              }
            }
            return NavigationDecision.prevent;
          },
          onPageFinished: (_) async {
            final ok = await controller.runJavaScriptReturningResult(
              'Boolean(window.passyConsignment && window.passyPhoto)',
            );
            if (mounted && ok != true && ok != 'true') widget.unavailable();
          },
        ),
      );
      await (controller.platform as AndroidWebViewController)
          .setOnShowFileSelector((params) async {
            try {
              final files = await ImagePicker().pickMultiImage(
                limit: 5,
                maxWidth: 1600,
                imageQuality: 90,
              );
              return files
                  .take(5)
                  .map((f) => Uri.file(f.path).toString())
                  .toList();
            } catch (failure, trace) { reportPassyError(failure, trace, 'consignment_frame_stub:77');
              return <String>[];
            }
          });
      await controller.addJavaScriptChannel(
        'PassyIntake',
        onMessageReceived: (event) async {
          if (!mounted || event.message.length > 43 * 1024 * 1024) return;
          final data = jsonDecode(event.message);
          if (data is! Map<String, dynamic> ||
              data['channel'] != 'passy-consignment' ||
              data['id'] is! int) {
            return;
          }
          void reply(Map<String, dynamic> result) {
            if (!mounted) return;
            final json = jsonEncode({'id': data['id'], ...result});
            controller.runJavaScript('window.passyReply($json)');
          }

          final result = await widget.send(
            data,
            (sent, total) => reply({
              'progress': {'sent': sent, 'total': total},
            }),
          );
          reply(result);
        },
      );
      if (!mounted) return;
      await controller.loadFlutterAsset('web/ky-gui-dem-mua/index.html');
      if (mounted) setState(() => view = controller);
    } catch (failure, trace) { reportPassyError(failure, trace, 'consignment_frame_stub:109');
      if (mounted) widget.unavailable();
    }
  }

  @override
  Widget build(BuildContext context) => view == null
      ? const SizedBox.expand()
      : WebViewWidget(
          controller: view!,
          gestureRecognizers: {
            Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new),
          },
        );
}
