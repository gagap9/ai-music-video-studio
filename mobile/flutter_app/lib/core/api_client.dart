import 'package:dio/dio.dart';

import 'token_storage.dart';

class ApiClient {
  ApiClient({
    TokenStorage? storage,
    Dio? dio,
    String? baseUrl,
  })  : storage = storage ?? TokenStorage(),
        dio = dio ??
            Dio(
              BaseOptions(
                baseUrl: baseUrl ?? resolveBaseUrl(),
                connectTimeout: const Duration(seconds: 20),
                receiveTimeout: const Duration(seconds: 30),
                sendTimeout: const Duration(seconds: 60),
                headers: const {
                  'Content-Type': 'application/json',
                  'Accept': 'application/json',
                },
              ),
            ) {
    this.dio.interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) async {
              final token = await this.storage.readToken();
              if (token != null && token.isNotEmpty) {
                options.headers['Authorization'] = 'Bearer $token';
              } else {
                options.headers.remove('Authorization');
              }
              handler.next(options);
            },
          ),
        );
  }

  final TokenStorage storage;
  final Dio dio;

  static String resolveBaseUrl({
    Uri? appUri,
    String? configuredUrl,
  }) {
    final configured = configuredUrl ??
        const String.fromEnvironment('API_BASE_URL');
    if (configured.isNotEmpty) {
      return configured.endsWith('/') ? configured : '$configured/';
    }

    final host = (appUri ?? Uri.base).host;
    final match = RegExp(r'^(.*)-5173\.app\.github\.dev$').firstMatch(host);
    if (match != null) {
      final apiHost = '${match.group(1)}-8000.app.github.dev';
      return Uri.https(apiHost, '/api/v1/').toString();
    }

    if (host == 'localhost' || host == '127.0.0.1') {
      return 'http://$host:8000/api/v1/';
    }

    return 'http://10.0.2.2:8000/api/v1/';
  }

  Future<Map<String, dynamic>> getHealth() async {
    final response = await dio.get('health');
    if (response.data is Map) {
      return Map<String, dynamic>.from(response.data as Map);
    }
    throw const FormatException('Invalid health response');
  }
}
