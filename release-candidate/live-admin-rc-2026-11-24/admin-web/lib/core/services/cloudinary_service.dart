import 'dart:typed_data';
import 'dart:convert';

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
    if (bytes.isEmpty) throw Exception('The selected image is empty.');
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

    final http.Response response;
    try {
      response = await http.Response.fromStream(
          await request.send().timeout(const Duration(seconds: 60)));
    } catch (e) {
      // No internet, DNS failure, timeout, etc.
      throw Exception('Cloudinary network error: $e');
    }

    if (response.statusCode != 200) {
      throw Exception('Cloudinary upload failed (${response.statusCode}).');
    }

    final json = jsonDecode(response.body) as Map<String, dynamic>;
    final secureUrl = json['secure_url'];
    final parsedUrl = secureUrl is String ? Uri.tryParse(secureUrl) : null;
    if (parsedUrl == null ||
        parsedUrl.scheme != 'https' ||
        parsedUrl.host.isEmpty) {
      throw Exception('Cloudinary returned an invalid image URL.');
    }
    return parsedUrl.toString();
  }
}
