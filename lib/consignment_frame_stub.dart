import 'package:flutter/widgets.dart';

typedef ConsignmentMessage = Future<Map<String, dynamic>> Function(
  Map<String, dynamic> message,
);

Widget consignmentFrame(ConsignmentMessage onMessage) => const SizedBox.shrink();
