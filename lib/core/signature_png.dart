import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'widgets.dart' show SignaturePainter;

/// Draws the strokes from a SignaturePad (normalised 0..1) on white and returns
/// them as 'data:image/png;base64,...', the format the server expects.
/// [padSize] is the size of the pad on screen, so the signature is not stretched.
Future<String> signatureDataUrl(List<List<Offset>> strokes, Size padSize) async {
  const scale = 2.0;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(scale);
  canvas.drawRect(Offset.zero & padSize, Paint()..color = Colors.white);
  SignaturePainter(strokes).paint(canvas, padSize);
  final picture = recorder.endRecording();
  final image = await picture.toImage((padSize.width * scale).ceil(), (padSize.height * scale).ceil());
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  picture.dispose();
  if (data == null) throw Exception('Could not read the signature. Please sign again.');
  return 'data:image/png;base64,${base64Encode(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes))}';
}
