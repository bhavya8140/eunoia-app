import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../config/api_config.dart';

class ApiException implements Exception {
  final String message;
  ApiException(this.message);

  @override
  String toString() => message;
}

class ApiService {
  static const String _accessKey = 'eunoia_access_token';
  static const String _refreshKey = 'eunoia_refresh_token';

  static Future<String?>? _refreshing;

  static Map<String, String> _headers({String? token}) => {
    'Content-Type': 'application/json',
    'Accept': 'application/json',
    if (token != null) 'Authorization': 'Bearer $token',
  };

  static String _errorMessage(http.Response response) {
    try {
      final data = jsonDecode(response.body);
      if (data is Map && data['detail'] != null) {
        final detail = data['detail'];
        if (detail is String) return detail;
        if (detail is List) {
          return detail.map((e) => e['msg'] ?? e.toString()).join('\n');
        }
        return detail.toString();
      }
    } catch (_) {}
    return 'Request failed (${response.statusCode})';
  }

  static Future<String?> getStoredAccessToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_accessKey);
  }

  static Future<String?> getStoredRefreshToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_refreshKey);
  }

  static Future<void> saveTokens(
    String accessToken,
    String refreshToken,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_accessKey, accessToken);
    await prefs.setString(_refreshKey, refreshToken);
  }

  static Future<void> clearTokens() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_accessKey);
    await prefs.remove(_refreshKey);
  }

  // Only one refresh request runs at a time, even if several
  // API requests receive 401 simultaneously.
  static Future<String?> refreshAccessToken() async {
    if (_refreshing != null) return _refreshing!;

    final future = _performRefresh();
    _refreshing = future;

    try {
      return await future;
    } finally {
      if (identical(_refreshing, future)) {
        _refreshing = null;
      }
    }
  }

  static Future<String?> _performRefresh() async {
    final refreshToken = await getStoredRefreshToken();

    if (refreshToken == null || refreshToken.isEmpty) {
      await clearTokens();
      return null;
    }

    try {
      final response = await http.post(
        Uri.parse('${ApiConfig.baseUrl}/auth/refresh'),
        headers: _headers(),
        body: jsonEncode({'refresh_token': refreshToken}),
      ).timeout(ApiConfig.timeout);

      if (response.statusCode == 401 ||
          response.statusCode == 400) {
        await clearTokens();
        return null;
      }

      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw ApiException(_errorMessage(response));
      }

      final data = jsonDecode(response.body);
      final access = data['access_token'];
      final refresh = data['refresh_token'];

      if (access is! String || access.isEmpty ||
          refresh is! String || refresh.isEmpty) {
        throw ApiException('The server returned invalid refreshed tokens.');
      }

      await saveTokens(access, refresh);
      return access;
    } on ApiException {
      rethrow;
    } catch (_) {
      throw ApiException(
        'Unable to refresh your session. Check your internet connection.',
      );
    }
  }

  static Future<http.Response> _send(
    String method,
    String endpoint, {
    String? token,
    Map<String, dynamic>? body,
  }) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}$endpoint');
    final headers = _headers(token: token);

    try {
      switch (method) {
        case 'GET':
          return await http.get(uri, headers: headers)
              .timeout(ApiConfig.timeout);
        case 'POST':
          return await http.post(
            uri,
            headers: headers,
            body: jsonEncode(body ?? {}),
          ).timeout(ApiConfig.timeout);
        case 'DELETE':
          return await http.delete(uri, headers: headers).timeout(ApiConfig.timeout);
        case 'PUT':
          return await http.put(
            uri,
            headers: headers,
            body: jsonEncode(body ?? {}),
          ).timeout(ApiConfig.timeout);
        default:
          throw ApiException('Unsupported request method.');
      }
    } on ApiException {
      rethrow;
    } catch (_) {
      throw ApiException(
        'Cannot connect to Eunoia server. Check that the backend is running.',
      );
    }
  }

  static Future<http.Response> _authorizedRequest(
    String method,
    String endpoint, {
    String? token,
    Map<String, dynamic>? body,
  }) async {
    var response = await _send(
      method,
      endpoint,
      token: token,
      body: body,
    );

    final isAuthEndpoint = endpoint.startsWith('/auth/');

    if (response.statusCode == 401 &&
        token != null &&
        !isAuthEndpoint) {
      final newToken = await refreshAccessToken();

      if (newToken == null) {
        throw ApiException('Your session expired. Please log in again.');
      }

      response = await _send(
        method,
        endpoint,
        token: newToken,
        body: body,
      );
    }

    return response;
  }

  static Future<Map<String, dynamic>> get(
    String endpoint, {
    String? token,
  }) async {
    final response = await _authorizedRequest(
      'GET',
      endpoint,
      token: token,
    );

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return jsonDecode(response.body) as Map<String, dynamic>;
    }
    throw ApiException(_errorMessage(response));
  }

  static Future<List<dynamic>> getList(
    String endpoint, {
    String? token,
  }) async {
    final response = await _authorizedRequest(
      'GET',
      endpoint,
      token: token,
    );

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body);
      if (data is List) return data;
      throw ApiException('Unexpected list response from server.');
    }
    throw ApiException(_errorMessage(response));
  }


  static Future<Map<String, dynamic>> put(
    String endpoint,
    Map<String, dynamic> body, {
    String? token,
  }) async {
    final response = await _authorizedRequest(
      'PUT',
      endpoint,
      token: token,
      body: body,
    );

    if (response.statusCode >= 200 && response.statusCode < 300) {
      if (response.body.isEmpty) return {};
      return jsonDecode(response.body) as Map<String, dynamic>;
    }
    throw ApiException(_errorMessage(response));
  }

  static Future<Map<String, dynamic>> post(
    String endpoint,
    Map<String, dynamic> body, {
    String? token,
  }) async {
    final response = await _authorizedRequest(
      'POST',
      endpoint,
      token: token,
      body: body,
    );

    if (response.statusCode >= 200 && response.statusCode < 300) {
      if (response.body.isEmpty) return {};
      return jsonDecode(response.body) as Map<String, dynamic>;
    }
    throw ApiException(_errorMessage(response));
  }


  static Future<Map<String, dynamic>> delete(
    String endpoint, {
    String? token,
  }) async {
    final response = await _authorizedRequest(
      'DELETE', endpoint, token: token,
    );
    if (response.statusCode >= 200 && response.statusCode < 300) {
      if (response.body.isEmpty) return {};
      return jsonDecode(response.body) as Map<String, dynamic>;
    }
    throw ApiException(_errorMessage(response));
  }
}
