import 'dart:typed_data';

/// Not on the web: nothing opens; the caller tells the person to use the web app.
Future<bool> openBytes(Uint8List bytes, String contentType, String fileName) async => false;
