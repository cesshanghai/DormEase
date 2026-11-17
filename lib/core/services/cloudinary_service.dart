import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config.dart';

/// Uploads an image to Cloudinary (unsigned preset) and returns its https URL.
/// Only the URL is saved in Firestore, so documents stay tiny.
class CloudinaryService {
  static Future<String> uploadImage(
    Uint8List bytes, {
    String folder = 'dormease',
    String filename = 'upload.jpg',
  }) async {
    if (AppConfig.cloudName.startsWith('YOUR_') ||
        AppConfig.uploadPreset.startsWith('YOUR_')) {
      throw Exception(
          'Cloudinary is not configured. Edit lib/core/config.dart.');
    }

    final uri = Uri.parse(
        'https://api.cloudinary.com/v1_1/${AppConfig.cloudName}/image/upload');
    final request = http.MultipartRequest('POST', uri)
      ..fields['upload_preset'] = AppConfig.uploadPreset
      ..fields['folder'] = folder
      ..files
          .add(http.MultipartFile.fromBytes('file', bytes, filename: filename));

    debugPrint(
        'CLOUDINARY: uploading ${bytes.length} bytes to cloud "${AppConfig.cloudName}" with preset "${AppConfig.uploadPreset}"');

    final http.Response response;
    try {
      response = await http.Response.fromStream(
          await request.send().timeout(const Duration(seconds: 60)));
    } catch (e) {
      // No internet, DNS failure, timeout, etc.
      throw Exception('Cloudinary network error: $e');
    }

    debugPrint(
        'CLOUDINARY: status=${response.statusCode} body=${response.body}');

    if (response.statusCode != 200) {
      throw Exception(
          'Cloudinary upload failed (${response.statusCode}): ${response.body}');
    }

    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return json['secure_url'] as String;
  }
}
