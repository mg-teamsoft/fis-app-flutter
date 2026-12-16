import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:fis_app_flutter/app/config/api_config.dart';
import 'package:fis_app_flutter/app/config/auth_config.dart';
import 'package:fis_app_flutter/app/services/auth_navigation.dart';
import 'package:flutter/foundation.dart'
    show
        TargetPlatform,
        ValueNotifier,
        defaultTargetPlatform,
        kDebugMode,
        kIsWeb;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ApiClient {
  factory ApiClient() => _instance;
  ApiClient._internal() {
    _dio = Dio(
      BaseOptions(
        baseUrl: ApiConfig.baseUrl,
        connectTimeout: Duration(milliseconds: ApiConfig.connectTimeoutMs),
        receiveTimeout: Duration(milliseconds: ApiConfig.receiveTimeoutMs),
        headers: {'Content-Type': 'application/json'},
      ),
    );

    // 1) İstek/yanıt logları (şifre gibi alanları maskele)
    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (kDebugMode) {
            print('--> ${options.method} ${options.uri.path}');
          }
          handler.next(options);
        },
        onResponse: (response, handler) {
          if (kDebugMode) {
            print(
              '<-- ${response.statusCode} ${response.requestOptions.uri.path}',
            );
          }
          handler.next(response);
        },
        onError: (e, handler) {
          if (kDebugMode) {
            print(
              'xxx ${e.response?.statusCode ?? ''} ${e.requestOptions.uri.path}',
            );
          }
          handler.next(e);
        },
      ),
    );

    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          final token = _tokenCache ?? await getValidToken();
          final requiredToken = options.extra['requiredSessionToken'];
          if (requiredToken != null && requiredToken != token) {
            handler.reject(
              DioException(
                requestOptions: options,
                type: DioExceptionType.cancel,
                message: 'Session changed',
              ),
            );
            return;
          }
          if (token != null && token.isNotEmpty) {
            options.headers[AuthConfig.authorizationHeader] =
                '${AuthConfig.bearerPrefix} $token';
          }
          handler.next(options);
        },
        onResponse: (response, handler) {
          handler.next(response);
        },
        onError: (e, handler) async {
          final path = e.requestOptions.uri.path;
          final isLoginRequest = path.endsWith('/api/auth/login');

          final requiredToken = e.requestOptions.extra['requiredSessionToken'];
          if (e.response?.statusCode == 401 &&
              !isLoginRequest &&
              (requiredToken == null || requiredToken == _tokenCache)) {
            // Token expired or invalid
            await clearToken();

            // Notify listeners (UI) to redirect to login
            await AuthNavigation.redirectToLogin(
              message: AuthConfig.sessionExpiredMessage,
            );

            // Optionally swallow the error if you don’t want to show a dialog
          }
          handler.next(e);
        },
      ),
    );
  }
  static final ApiClient _instance = ApiClient._internal();

  late final Dio _dio;
  Dio get dio => _dio;

  // ---- Token storage
  // Preserve the previous no-reset policy and retain a migration backup on Android.
  final _storage = const FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false, migrateWithBackup: true),
  );
  final sessionRevision = ValueNotifier<int>(0);
  String? _tokenCache;
  int? _expCache;

  /// Save token and its expiry (in seconds since epoch)
  Future<void> saveToken(String token, {int? expUnixSeconds}) async {
    sessionRevision.value++;
    _tokenCache = token;
    _expCache = expUnixSeconds;
    await _writeValue(AuthConfig.tokenKey, token);
    if (expUnixSeconds != null) {
      await _writeValue(AuthConfig.tokenExpKey, expUnixSeconds.toString());
    }
  }

  /// Get token if still valid
  Future<String?> getValidToken() async {
    _tokenCache ??= await _readValue(AuthConfig.tokenKey);

    final expStr = await _readValue(AuthConfig.tokenExpKey);
    if (expStr != null) _expCache = int.tryParse(expStr);

    if (_expCache != null) {
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final effectiveExp = _expCache! - AuthConfig.tokenSkewSeconds;
      if (effectiveExp <= now) {
        await clearToken();
        return null;
      }
    }
    return _tokenCache;
  }

  Future<void> clearToken() async {
    sessionRevision.value++;
    _tokenCache = null;
    _expCache = null;
    _dio.options.headers.remove(AuthConfig.authorizationHeader);
    _dio.options.headers.remove('Cookie');
    await _deleteValue(AuthConfig.tokenKey);
    await _deleteValue(AuthConfig.tokenExpKey);
  }

  Future<void> rememberScanOwner(String token, String userId) async {
    await _writeValue(
      'quick_scan_verified_owner',
      jsonEncode({
        'tokenHash': sha256.convert(utf8.encode(token)).toString(),
        'userId': userId,
      }),
    );
  }

  Future<String?> scanOwner(String token) async {
    final raw = await _readValue('quick_scan_verified_owner');
    if (raw == null) return null;
    try {
      final dynamic data = jsonDecode(raw);
      if (data is! Map<String, dynamic> ||
          data['tokenHash'] is! String ||
          data['userId'] is! String ||
          (data['userId'] as String).isEmpty) {
        return null;
      }
      return data['tokenHash'] == sha256.convert(utf8.encode(token)).toString()
          ? data['userId'] as String?
          : null;
    } on FormatException {
      // Derived identity cache may be refreshed from the authenticated API;
      // receipt journals and images are never deleted to repair this cache.
      return null;
    }
  }

  bool get _useSharedPrefsStorage =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.macOS;

  Future<void> _writeValue(String key, String value) async {
    if (_useSharedPrefsStorage) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, value);
      return;
    }

    await _storage.write(key: key, value: value);
  }

  Future<String?> _readValue(String key) async {
    if (_useSharedPrefsStorage) {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString(key);
    }

    return _storage.read(key: key);
  }

  Future<void> _deleteValue(String key) async {
    if (_useSharedPrefsStorage) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(key);
      return;
    }

    await _storage.delete(key: key);
  }
}
