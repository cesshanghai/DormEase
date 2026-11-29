import 'package:dormease/core/config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('emulator room links use the current local Admin web origin', () {
    expect(
      AppConfig.portalBaseUrlForMode(
        useEmulators: true,
        webOrigin: 'http://127.0.0.1:53424',
      ),
      'http://127.0.0.1:53424',
    );
  });

  test('normal room links retain the configured production portal', () {
    expect(
      AppConfig.portalBaseUrlForMode(
        useEmulators: false,
        webOrigin: 'http://127.0.0.1:53424',
      ),
      AppConfig.portalBaseUrl,
    );
    expect(AppConfig.portalBaseUrl, 'https://dormease-1e968.web.app');
  });
}
