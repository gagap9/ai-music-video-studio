import 'package:ai_music_video_studio/core/api_client.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ApiClient.resolveBaseUrl', () {
    test('maps Codespaces Flutter port to the API port', () {
      final url = ApiClient.resolveBaseUrl(
        appUri: Uri.parse(
          'https://jubilant-broccoli-r7xxw96j9grgfxwpx-5173.app.github.dev/',
        ),
      );

      expect(
        url,
        'https://jubilant-broccoli-r7xxw96j9grgfxwpx-8000.app.github.dev/api/v1/',
      );
    });

    test('normalizes an explicit API URL', () {
      final url = ApiClient.resolveBaseUrl(
        configuredUrl: 'https://api.example.test/api/v1',
      );
      expect(url, 'https://api.example.test/api/v1/');
    });

    test('uses localhost during local web development', () {
      final url = ApiClient.resolveBaseUrl(
        appUri: Uri.parse('http://localhost:5173/'),
      );
      expect(url, 'http://localhost:8000/api/v1/');
    });
  });
}
