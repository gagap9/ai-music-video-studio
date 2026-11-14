import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import 'api_client.dart';
import 'auth_service.dart';
import 'token_storage.dart';

enum AuthStatus { initializing, authenticated, unauthenticated }

class AuthController extends ChangeNotifier {
  factory AuthController({TokenStorage? storage, ApiClient? api}) {
    final resolvedStorage = storage ?? api?.storage ?? TokenStorage();
    final resolvedApi = api ?? ApiClient(storage: resolvedStorage);
    return AuthController._(resolvedStorage, resolvedApi);
  }

  AuthController._(this._storage, this.api) {
    _service = AuthService(api, _storage);
    _restoreSession();
  }

  final TokenStorage _storage;
  final ApiClient api;
  late final AuthService _service;

  AuthStatus _status = AuthStatus.initializing;
  Map<String, dynamic>? _user;

  AuthStatus get status => _status;
  bool get isAuthenticated => _status == AuthStatus.authenticated;
  Map<String, dynamic>? get user => _user;

  Future<void> _restoreSession() async {
    try {
      final token = await _storage.readToken();
      if (token == null || token.isEmpty) {
        _status = AuthStatus.unauthenticated;
      } else {
        try {
          _user = await _service.currentUser();
          _status = AuthStatus.authenticated;
        } on DioException catch (error) {
          if (error.response?.statusCode == 401 ||
              error.response?.statusCode == 403) {
            await _storage.deleteToken();
            _status = AuthStatus.unauthenticated;
          } else {
            // Retain the session during a temporary network outage.
            _status = AuthStatus.authenticated;
          }
        }
      }
    } catch (_) {
      _status = AuthStatus.unauthenticated;
      _user = null;
    }
    notifyListeners();
  }

  Future<void> register({
    required String email,
    required String password,
  }) async {
    await _service.register(email: email, password: password);
    await login(email: email, password: password);
  }

  Future<void> login({
    required String email,
    required String password,
  }) async {
    await _service.login(email: email, password: password);
    try {
      _user = await _service.currentUser();
      _status = AuthStatus.authenticated;
      notifyListeners();
    } catch (_) {
      await _storage.deleteToken();
      _user = null;
      _status = AuthStatus.unauthenticated;
      notifyListeners();
      rethrow;
    }
  }

  Future<void> logout() async {
    await _service.logout();
    _user = null;
    _status = AuthStatus.unauthenticated;
    notifyListeners();
  }
}

final authController = AuthController();
