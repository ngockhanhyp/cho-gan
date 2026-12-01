import 'package:flutter/widgets.dart';

typedef ConsignmentProgress = void Function(int sent, int total);

typedef ConsignmentMessage = Future<Map<String, dynamic>> Function(
  Map<String, dynamic> message, ConsignmentProgress progress,
);

Widget consignmentFrame(ConsignmentMessage onMessage, {required bool protectingSubmission}) => const SizedBox.shrink();
