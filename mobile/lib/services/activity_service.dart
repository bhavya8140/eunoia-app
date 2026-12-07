import 'api_service.dart';
import 'auth_service.dart';

class ActivityService {
  static Future<Map<String, dynamic>> getDashboard() async {
    final token = await AuthService.getAccessToken();

    return ApiService.get(
      '/activity/dashboard',
      token: token,
    );
  }
}
