import 'api_service.dart';
import 'auth_service.dart';

class IntelligenceService {
  static Future<List<Map<String, dynamic>>> getConversationHistory(
    String conversationId, {
    int limit = 20,
  }) async {
    final token = await AuthService.getAccessToken();

    final response = await ApiService.get(
      '/intelligence/conversations/$conversationId/history?limit=$limit',
      token: token,
    );

    final records = response['records'];

    if (records is! List) {
      throw ApiException('Invalid AI insights response from server.');
    }

    return records
        .whereType<Map>()
        .map((record) => Map<String, dynamic>.from(record))
        .toList();
  }

  static Future<Map<String, dynamic>> getMessageSuggestion(
    String messageId,
  ) async {
    final token = await AuthService.getAccessToken();

    return ApiService.get(
      '/intelligence/messages/$messageId/suggestion',
      token: token,
    );
  }


  static Future<String> rewriteDraft(
    String text,
    String tone,
  ) async {
    final token = await AuthService.getAccessToken();

    final response = await ApiService.post(
      '/intelligence/rewrite',
      {'text': text, 'tone': tone},
      token: token,
    );

    final rewritten = response['rewritten_text'];

    if (rewritten is! String || rewritten.trim().isEmpty) {
      throw ApiException('The AI returned an invalid rewrite.');
    }

    return rewritten.trim();
  }

}
