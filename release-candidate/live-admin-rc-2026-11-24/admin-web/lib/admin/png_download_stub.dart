import 'dart:typed_data';

/// Used on platforms where a browser download isn't possible.
Future<bool> downloadPng(String filename, Uint8List bytes) async => false;
