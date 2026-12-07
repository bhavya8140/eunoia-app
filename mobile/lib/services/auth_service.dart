import 'package:google_sign_in/google_sign_in.dart';

import '../models/user_model.dart';
import 'api_service.dart';

const String _googleServerClientId = String.fromEnvironment(
  'GOOGLE_SERVER_CLIENT_ID',
  defaultValue:
      '936590015203-1b8v7pu1m8idm8k7acmcik2nb0r4d13u.apps.googleusercontent.com',
);

class AuthService {
  static Future<void>? _googleInitialization;

  static Future<void> _initializeGoogleSignIn() {
    return _googleInitialization ??= GoogleSignIn.instance.initialize(
      serverClientId: _googleServerClientId,
    );
  }

  static Future<UserModel> googleLogin() async {
    try {
      await _initializeGoogleSignIn();

      if (!GoogleSignIn.instance.supportsAuthenticate()) {
        throw ApiException(
          'Google sign-in is not supported on this platform.',
        );
      }

      final account = await GoogleSignIn.instance.authenticate();
      final idToken = account.authentication.idToken;

      if (idToken == null || idToken.isEmpty) {
        throw ApiException(
          'Google did not provide an ID token. Check the Android OAuth configuration.',
        );
      }

      final result = await ApiService.post('/auth/google', {
        'id_token': idToken,
      });

      final access = result['access_token'];
      final refresh = result['refresh_token'];

      if (access is! String || access.isEmpty ||
          refresh is! String || refresh.isEmpty) {
        throw ApiException(
          'The server did not return both authentication tokens.',
        );
      }

      await ApiService.saveTokens(access, refresh);

      try {
        return await getCurrentUser();
      } catch (_) {
        await ApiService.clearTokens();
        rethrow;
      }
    } on GoogleSignInException catch (e) {
      final detail = e.description?.trim();
      if (e.code == GoogleSignInExceptionCode.canceled) {
        // Credential Manager can report a configuration failure as "canceled"
        // after the user selects an account. Preserve its detail for diagnosis.
        final suffix = detail == null || detail.isEmpty ? '' : ' Details: $detail';
        throw ApiException(
          'Google sign-in did not complete. This can be an OAuth configuration '
          'problem rather than a user cancellation. Check that the Android '
          'OAuth client matches package com.vijinx.eunoia and the APK signing '
          'SHA-1, and that serverClientId is the Web application client ID.'
          '$suffix',
        );
      }
      throw ApiException(
        'Google sign-in failed: ${detail == null || detail.isEmpty ? e.code.name : detail}',
      );
    }
  }

  static Future<String> getAccessToken() async {
    final token = await ApiService.getStoredAccessToken();

    if (token == null || token.isEmpty) {
      throw ApiException('Please log in again.');
    }

    return token;
  }

  static Future<void> register({
    required String email,
    required String username,
    required String displayName,
    required String password,
  }) async {
    // Account creation is deliberately separate from sign-in.
    // The user must explicitly authenticate after registering.
    await ApiService.post('/auth/register', {
      'email': email.trim(),
      'username': username.trim(),
      'display_name': displayName.trim(),
      'password': password,
    });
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
    } on ApiException catch (e) {
      // A connection failure does not mean the saved session is invalid.
      // Keep tokens and let the app offer a retry. Clear them only when the
      // server explicitly rejects the refresh token.
      if (e.message == 'Your session expired. Please log in again.') {
        await ApiService.clearTokens();
        return null;
      }
      rethrow;
    } catch (_) {
      // Preserve credentials on unexpected/transient failures too.
      rethrow;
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
