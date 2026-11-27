import '../models/user_model.dart';
import 'api_service.dart';

class AuthService {
  static Future<String> getAccessToken() async {
    final token = await ApiService.getStoredAccessToken();

    if (token == null || token.isEmpty) {
      throw ApiException('Please log in again.');
    }

    return token;
  }

  static Future<UserModel> register({
    required String email,
    required String username,
    required String displayName,
    required String password,
  }) async {
    await ApiService.post('/auth/register', {
      'email': email.trim(),
      'username': username.trim(),
      'display_name': displayName.trim(),
      'password': password,
    });

    return login(
      usernameOrEmail: username.trim(),
      password: password,
    );
  }

  static Future<UserModel> login({
    required String usernameOrEmail,
    required String password,
  }) async {
    final result = await ApiService.post('/auth/login', {
      'username_or_email': usernameOrEmail.trim(),
      'password': password,
    });

    final access = result['access_token'];
    final refresh = result['refresh_token'];

    if (access is! String || access.isEmpty ||
        refresh is! String || refresh.isEmpty) {
      throw ApiException('The server did not return both authentication tokens.');
    }

    await ApiService.saveTokens(access, refresh);

    try {
      return await getCurrentUser();
    } catch (_) {
      await ApiService.clearTokens();
      rethrow;
    }
  }

  static Future<UserModel> getCurrentUser() async {
    final token = await getAccessToken();
    final result = await ApiService.get('/auth/me', token: token);
    return UserModel.fromJson(result);
  }

  static Future<UserModel?> restoreSession() async {
    final token = await ApiService.getStoredAccessToken();
    final refresh = await ApiService.getStoredRefreshToken();

    if ((token == null || token.isEmpty) &&
        (refresh == null || refresh.isEmpty)) {
      return null;
    }

    try {
      // If the access token has expired, ApiService renews it
      // automatically and retries this request.
      return await getCurrentUser();
    } catch (_) {
      await logout();
      return null;
    }
  }

  static Future<void> logout() async {
    final refresh = await ApiService.getStoredRefreshToken();

    try {
      if (refresh != null && refresh.isNotEmpty) {
        await ApiService.post('/auth/logout', {
          'refresh_token': refresh,
        });
      }
    } finally {
      await ApiService.clearTokens();
    }
  }
}
