import 'dart:convert';

import 'package:http/http.dart' as http;

/// One province / city / barangay from the PSGC API.
class PsgcItem {
  final String code, name;

  /// True for Metro Manila (NCR), which has no provinces: its cities hang
  /// directly under the region.
  final bool isRegion;
  const PsgcItem(this.code, this.name, {this.isRegion = false});
}

/// Philippine Standard Geographic Code (free public API, same source as the Laravel version).
class PsgcService {
  static const _base = 'https://psgc.gitlab.io/api';
  static const _ncr =
      PsgcItem('130000000', 'Metro Manila (NCR)', isRegion: true);
  static final Map<String, List<PsgcItem>> _cache = {};

  static Future<List<PsgcItem>> _load(String path,
      {bool isRegion = false}) async {
    final hit = _cache[path];
    if (hit != null) return hit;
    final res = await http
        .get(Uri.parse('$_base$path'))
        .timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) throw Exception('PSGC ${res.statusCode}');
    final data = jsonDecode(utf8.decode(res.bodyBytes)) as List<dynamic>;
    final list = [
      for (final e in data)
        if (e is Map && e['code'] is String && e['name'] is String)
          PsgcItem(e['code'] as String, e['name'] as String,
              isRegion: isRegion),
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return _cache[path] = list;
  }

  static Future<List<PsgcItem>> provinces() async {
    final list = [...await _load('/provinces/'), _ncr];
    list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  }

  static Future<List<PsgcItem>> cities(PsgcItem province) =>
      _load(province.isRegion
          ? '/regions/${province.code}/cities-municipalities/'
          : '/provinces/${province.code}/cities-municipalities/');

  static Future<List<PsgcItem>> barangays(PsgcItem city) =>
      _load('/cities-municipalities/${city.code}/barangays/');
}
