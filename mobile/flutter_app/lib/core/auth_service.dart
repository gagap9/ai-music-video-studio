import 'api_client.dart';
import 'token_storage.dart';

class AuthService {
  const AuthService(this.api, this.storage);

  final ApiClient api;
  final TokenStorage storage;

  Future<Map<String, dynamic>> register({
    required String email,
    required String password,
  }) async {
    final response = await api.dio.post(
      'auth/register',
      data: {'email': email, 'password': password},
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<void> login({
    required String email,
    required String password,
  }) async {
    final response = await api.dio.post(
      'auth/login',
      data: {'email': email, 'password': password},
    );

    final data = Map<String, dynamic>.from(response.data as Map);
    final token = data['access_token'];
    if (token is! String || token.isEmpty) {
      throw const FormatException(
        'Backend did not return a valid access token.',
      );
    }
    await storage.saveToken(token);
  }

  Future<Map<String, dynamic>> currentUser() async {
    final response = await api.dio.get('auth/me');
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<void> logout() => storage.deleteToken();
}
