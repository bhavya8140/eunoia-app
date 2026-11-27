import 'api_service.dart';
import 'auth_service.dart';

class DmService {
  static Future<List<Map<String, dynamic>>> searchUsers(
    String query,
  ) async {
    final cleaned = query.trim();

    if (cleaned.length < 2) return [];

    final token = await AuthService.getAccessToken();

    final results = await ApiService.getList(
      '/auth/users/search?q=${Uri.encodeQueryComponent(cleaned)}',
      token: token,
    );

    return results
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  static Future<List<Map<String, dynamic>>> getDirectMessages() async {
    final token = await AuthService.getAccessToken();

    final results = await ApiService.getList(
      '/conversations',
      token: token,
    );

    return results
        .map((item) => Map<String, dynamic>.from(item))
        .where((item) => item['conversation_type'] == 'direct')
        .toList();
  }

  static Future<Map<String, dynamic>> startConversation(
    String username,
  ) async {
    final token = await AuthService.getAccessToken();

    return ApiService.post(
      '/conversations/direct',
      {'username': username.trim()},
      token: token,
    );
  }
}
