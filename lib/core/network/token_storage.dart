import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/user_model.dart';

/// Cặp token trả về từ /auth/register, /auth/login, /auth/refresh.
class AuthTokens {
  final String accessToken;
  final String refreshToken;

  const AuthTokens({required this.accessToken, required this.refreshToken});
}

/// Interface lưu session (token + user) — tách lớp để dễ inject fake trong test.
abstract class TokenStorage {
  Future<AuthTokens?> readTokens();
  Future<void> saveTokens(AuthTokens tokens);
  Future<UserModel?> readUser();
  Future<void> saveUser(UserModel user);
  Future<void> clear();
}

/// Storage bảo mật sử dụng `flutter_secure_storage` (Android Keystore
/// EncryptedSharedPreferences / iOS Keychain / Windows Credential Manager).
///
/// - Tự động di chuyển một lần (one-time migration) token cũ từng lưu plaintext
///   trong [SharedPreferences] sang secure storage rồi xoá bản plaintext.
/// - Nếu chạy trong môi trường unit/widget test không có plugin native
///   ([MissingPluginException]), fallback an toàn sang [SharedPreferencesTokenStorage].
class SecureTokenStorage implements TokenStorage {
  static const _kAccessToken  = 'auth_access_token';
  static const _kRefreshToken = 'auth_refresh_token';
  static const _kUserJson     = 'auth_user_json';

  final FlutterSecureStorage _secure;
  final SharedPreferencesTokenStorage _legacy;

  SecureTokenStorage({
    FlutterSecureStorage? secureStorage,
    SharedPreferencesTokenStorage? legacyStorage,
  })  : _secure = secureStorage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(encryptedSharedPreferences: true),
            ),
        _legacy = legacyStorage ?? SharedPreferencesTokenStorage();

  @override
  Future<AuthTokens?> readTokens() async {
    try {
      final access  = await _secure.read(key: _kAccessToken);
      final refresh = await _secure.read(key: _kRefreshToken);
      if (access != null && refresh != null) {
        return AuthTokens(accessToken: access, refreshToken: refresh);
      }

      // One-time migration từ SharedPreferences plaintext (v1.0/v1.1)
      final legacy = await _legacy.readTokens();
      if (legacy != null) {
        await _secure.write(key: _kAccessToken, value: legacy.accessToken);
        await _secure.write(key: _kRefreshToken, value: legacy.refreshToken);
        final legacyUser = await _legacy.readUser();
        if (legacyUser != null) {
          await _secure.write(key: _kUserJson, value: jsonEncode(legacyUser.toJson()));
        }
        await _legacy.clear();
        return legacy;
      }
      return null;
    } on MissingPluginException {
      return _legacy.readTokens();
    } on FlutterError {
      return _legacy.readTokens();
    }
  }

  @override
  Future<void> saveTokens(AuthTokens tokens) async {
    try {
      await _secure.write(key: _kAccessToken, value: tokens.accessToken);
      await _secure.write(key: _kRefreshToken, value: tokens.refreshToken);
    } on MissingPluginException {
      await _legacy.saveTokens(tokens);
    } on FlutterError {
      await _legacy.saveTokens(tokens);
    }
  }

  @override
  Future<UserModel?> readUser() async {
    try {
      final raw = await _secure.read(key: _kUserJson);
      if (raw != null) {
        return _decodeUser(raw);
      }
      final legacyUser = await _legacy.readUser();
      if (legacyUser != null) {
        await _secure.write(key: _kUserJson, value: jsonEncode(legacyUser.toJson()));
        await _legacy.clearUserOnly();
        return legacyUser;
      }
      return null;
    } on MissingPluginException {
      return _legacy.readUser();
    } on FlutterError {
      return _legacy.readUser();
    }
  }

  @override
  Future<void> saveUser(UserModel user) async {
    try {
      await _secure.write(key: _kUserJson, value: jsonEncode(user.toJson()));
    } on MissingPluginException {
      await _legacy.saveUser(user);
    } on FlutterError {
      await _legacy.saveUser(user);
    }
  }

  @override
  Future<void> clear() async {
    try {
      await _secure.delete(key: _kAccessToken);
      await _secure.delete(key: _kRefreshToken);
      await _secure.delete(key: _kUserJson);
    } on MissingPluginException {
      // ignore — fallback below clears legacy too
    } on FlutterError {
      // ignore — headless unit test without binding
    }
    await _legacy.clear();
  }

  UserModel? _decodeUser(String raw) {
    try {
      return UserModel.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }
}

/// Impl bằng SharedPreferences — dùng làm fallback cho môi trường test hoặc
/// đọc dữ liệu cũ trong quá trình migration sang [SecureTokenStorage].
class SharedPreferencesTokenStorage implements TokenStorage {
  static const _kAccessToken  = 'auth_access_token';
  static const _kRefreshToken = 'auth_refresh_token';
  static const _kUserJson     = 'auth_user_json';

  Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

  @override
  Future<AuthTokens?> readTokens() async {
    final p       = await _prefs;
    final access  = p.getString(_kAccessToken);
    final refresh = p.getString(_kRefreshToken);
    if (access == null || refresh == null) return null;
    return AuthTokens(accessToken: access, refreshToken: refresh);
  }

  @override
  Future<void> saveTokens(AuthTokens tokens) async {
    final p = await _prefs;
    await p.setString(_kAccessToken, tokens.accessToken);
    await p.setString(_kRefreshToken, tokens.refreshToken);
  }

  @override
  Future<UserModel?> readUser() async {
    final p   = await _prefs;
    final raw = p.getString(_kUserJson);
    if (raw == null) return null;
    try {
      return UserModel.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null; // JSON hỏng → coi như chưa có user đã lưu
    }
  }

  @override
  Future<void> saveUser(UserModel user) async {
    final p = await _prefs;
    await p.setString(_kUserJson, jsonEncode(user.toJson()));
  }

  Future<void> clearUserOnly() async {
    final p = await _prefs;
    await p.remove(_kUserJson);
  }

  @override
  Future<void> clear() async {
    final p = await _prefs;
    await p.remove(_kAccessToken);
    await p.remove(_kRefreshToken);
    await p.remove(_kUserJson);
  }
}
