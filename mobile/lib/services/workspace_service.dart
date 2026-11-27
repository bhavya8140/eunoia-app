import '../models/workspace_model.dart';
import 'api_service.dart';
import 'auth_service.dart';

class WorkspaceService {
  static Future<List<WorkspaceModel>> getWorkspaces() async {
    final token = await AuthService.getAccessToken();

    final result = await ApiService.getList(
      '/workspaces',
      token: token,
    );

    return result
        .map((item) => WorkspaceModel.fromJson(
              Map<String, dynamic>.from(item),
            ))
        .toList();
  }

  static Future<WorkspaceModel> createWorkspace({
    required String name,
    String? description,
  }) async {
    final token = await AuthService.getAccessToken();

    final result = await ApiService.post(
      '/workspaces',
      {
        'name': name.trim(),
        'description': description?.trim().isEmpty == true
            ? null
            : description?.trim(),
      },
      token: token,
    );

    return WorkspaceModel.fromJson(result);
  }

  static Future<List<Map<String, dynamic>>> getMembers({
    required String workspaceId,
  }) async {
    final token = await AuthService.getAccessToken();

    final result = await ApiService.getList(
      '/workspaces/$workspaceId/members',
      token: token,
    );

    return result
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  static Future<Map<String, dynamic>> leaveWorkspace({
    required String workspaceId,
  }) async {
    final token = await AuthService.getAccessToken();

    return ApiService.post(
      '/workspaces/$workspaceId/leave',
      {},
      token: token,
    );
  }

  static Future<Map<String, dynamic>> addMember({
    required String workspaceId,
    required String email,
  }) async {
    final token = await AuthService.getAccessToken();

    return ApiService.post(
      '/workspaces/$workspaceId/members',
      {'email': email.trim()},
      token: token,
    );
   }

  static Future<void> deleteWorkspace({
    required String workspaceId,
  }) async {
    final token = await AuthService.getAccessToken();
    await ApiService.delete('/workspaces/$workspaceId', token: token);
  }
}