import '../../../core/network/token_storage.dart';
import '../../../models/user_model.dart';
import '../../../services/auth_service.dart';

/// Feature-first Auth Repository đóng gói `AuthService` + `TokenStorage` bảo mật.
class AuthRepository {
  final AuthService _authService;
  final TokenStorage _storage;

  AuthRepository({
    required AuthService authService,
    required TokenStorage storage,
  })  : _authService = authService,
        _storage = storage;

  Future<AuthTokens?> readStoredTokens() => _storage.readTokens();

  Future<UserModel?> readStoredUser() => _storage.readUser();

  Future<UserModel> login({required String email, required String password}) async {
    final res = await _authService.login(email: email, password: password);
    await _storage.saveTokens(res.tokens);
    await _storage.saveUser(res.user);
    return res.user;
  }

  Future<UserModel> register({
    required String name,
    required String email,
    required String password,
  }) async {
    final res = await _authService.register(name: name, email: email, password: password);
    await _storage.saveTokens(res.tokens);
    await _storage.saveUser(res.user);
    return res.user;
  }

  Future<void> logout() async {
    await _authService.logout();
    await _storage.clear();
  }
}
