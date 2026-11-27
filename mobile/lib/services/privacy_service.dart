import 'api_service.dart';
import 'auth_service.dart';

class PrivacyService {
  static Future<Map<String, dynamic>> getPreferences() async {
    final token = await AuthService.getAccessToken();
    return ApiService.get('/privacy/preferences', token: token);
  }

  static Future<Map<String, dynamic>> updatePreferences({
    required bool analysisEnabled,
    required int retentionDays,
  }) async {
    final token = await AuthService.getAccessToken();
    return ApiService.put(
      '/privacy/preferences',
      {
        'analysis_enabled': analysisEnabled,
        'retention_days': retentionDays,
      },
      token: token,
    );
  }
}
