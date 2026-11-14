import 'package:dio/dio.dart';

class ApiClient {
  // Otomatis menyesuaikan alamat API dengan port Codespaces.
  static String get baseUrl {
    const configuredUrl = String.fromEnvironment('API_BASE_URL');

    if (configuredUrl.isNotEmpty) {
      return configuredUrl.endsWith('/')
          ? configuredUrl
          : '$configuredUrl/';
    }

    final host = Uri.base.host;
    const flutterSuffix = '-5173.app.github.dev';

    if (host.endsWith(flutterSuffix)) {
      final apiHost = host.replaceFirst(
        flutterSuffix,
        '-8000.app.github.dev',
      );

      return Uri.https(apiHost, '/api/v1/').toString();
    }

    // Fallback untuk Android Emulator.
    return 'http://10.0.2.2:8000/api/v1/';
  }

  late final Dio dio = Dio(
    BaseOptions(
      baseUrl: baseUrl,
      connectTimeout: const Duration(seconds: 20),
      receiveTimeout: const Duration(seconds: 30),
      headers: {
        'Content-Type': 'application/json',
      },
    ),
  );

  Future<Map<String, dynamic>> getHealth() async {
    final response = await dio.get('health');

    if (response.data is Map<String, dynamic>) {
      return response.data as Map<String, dynamic>;
    }

    throw const FormatException('Invalid health response');
  }
}
