import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shopsnap/core/network/token_storage.dart';
import 'package:shopsnap/models/user_model.dart';

class _MockFlutterSecureStorage extends Mock implements FlutterSecureStorage {}

void main() {
  late _MockFlutterSecureStorage mockSecure;
  late SecureTokenStorage storage;
  late Map<String, String> secureStore;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    secureStore = {};
    mockSecure = _MockFlutterSecureStorage();

    when(() => mockSecure.read(key: any(named: 'key'))).thenAnswer((inv) async {
      final k = inv.namedArguments[#key] as String;
      return secureStore[k];
    });
    when(() => mockSecure.write(
          key: any(named: 'key'),
          value: any(named: 'value'),
        )).thenAnswer((inv) async {
      final k = inv.namedArguments[#key] as String;
      final v = inv.namedArguments[#value] as String?;
      if (v == null) {
        secureStore.remove(k);
      } else {
        secureStore[k] = v;
      }
    });
    when(() => mockSecure.delete(key: any(named: 'key'))).thenAnswer((inv) async {
      final k = inv.namedArguments[#key] as String;
      secureStore.remove(k);
    });

    storage = SecureTokenStorage(secureStorage: mockSecure);
  });

  test('saveTokens & readTokens persist vào FlutterSecureStorage, không ghi plaintext SharedPreferences',
      () async {
    await storage.saveTokens(
      const AuthTokens(accessToken: 'acc-1', refreshToken: 'ref-1'),
    );

    final tokens = await storage.readTokens();
    expect(tokens?.accessToken, 'acc-1');
    expect(tokens?.refreshToken, 'ref-1');
    expect(secureStore['auth_access_token'], 'acc-1');
    expect(secureStore['auth_refresh_token'], 'ref-1');

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('auth_access_token'), isNull);
    expect(prefs.getString('auth_refresh_token'), isNull);
  });

  test('one-time migration: đọc token cũ từ SharedPreferences → ghi sang secure storage → xoá bản plaintext',
      () async {
    final legacyUser = UserModel(
      id: 'u-1',
      email: 'a@test.com',
      name: 'User A',
      createdAt: DateTime.utc(2026, 10, 1),
    );
    SharedPreferences.setMockInitialValues({
      'auth_access_token': 'old-acc',
      'auth_refresh_token': 'old-ref',
      'auth_user_json': jsonEncode(legacyUser.toJson()),
    });

    final migrated = await storage.readTokens();
    expect(migrated?.accessToken, 'old-acc');
    expect(migrated?.refreshToken, 'old-ref');

    // Đã chuyển sang secure storage
    expect(secureStore['auth_access_token'], 'old-acc');
    expect(secureStore['auth_refresh_token'], 'old-ref');
    expect(secureStore['auth_user_json'], isNotNull);

    // Đã xoá hoàn toàn bản plaintext trong SharedPreferences
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('auth_access_token'), isNull);
    expect(prefs.getString('auth_refresh_token'), isNull);
    expect(prefs.getString('auth_user_json'), isNull);
  });

  test('clear xoá sạch cả secure storage và legacy storage', () async {
    await storage.saveTokens(
      const AuthTokens(accessToken: 'acc', refreshToken: 'ref'),
    );
    await storage.clear();

    expect(await storage.readTokens(), isNull);
    expect(secureStore, isEmpty);
  });
}
