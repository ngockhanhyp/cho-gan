import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';

Future<Uint8List?> capturePassyPhoto() async {
  final photo = await ImagePicker().pickImage(
    source: ImageSource.camera,
    maxWidth: 1600,
    imageQuality: 85,
  );
  return photo?.readAsBytes();
}
