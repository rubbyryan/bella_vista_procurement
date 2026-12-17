import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// Opens the file in a new tab through a temporary object URL (no file leaves the browser).
Future<bool> openBytes(Uint8List bytes, String contentType, String fileName) async {
  final blob = web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: contentType));
  final url = web.URL.createObjectURL(blob);
  final tab = web.window.open(url, '_blank');
  if (tab == null) {
    // Pop-up blocked: download it instead.
    final a = web.HTMLAnchorElement()
      ..href = url
      ..download = fileName;
    a.click();
  }
  Future<void>.delayed(const Duration(minutes: 1), () => web.URL.revokeObjectURL(url));
  return true;
}
