
import '../models/channel_model.dart';
import 'api_service.dart';
import 'auth_service.dart';

class ChannelService {
  static Future<List<ChannelModel>> getChannels(
    String workspaceId,
  ) async {
    final token = await AuthService.getAccessToken();

    final result = await ApiService.getList(
      '/workspaces/$workspaceId/channels',
      token: token,
    );

    return result
        .map((item) => ChannelModel.fromJson(
              Map<String, dynamic>.from(item),
            ))
        .toList();
  }

  static Future<ChannelModel> createChannel({
    required String workspaceId,
    required String name,
    String? description,
  }) async {
    final token = await AuthService.getAccessToken();

    final result = await ApiService.post(
      '/workspaces/$workspaceId/channels',
      {
        'name': name.trim(),
        'description': description?.trim().isEmpty == true
            ? null
            : description?.trim(),
      },
      token: token,
    );

    return ChannelModel.fromJson(result);
  }

  static Future<Map<String, dynamic>> addMember({
    required String workspaceId,
    required String channelId,
    required String email,
  }) async {
    final token = await AuthService.getAccessToken();

    return ApiService.post(
      '/workspaces/$workspaceId/channels/$channelId/members',
      {'email': email.trim()},
      token: token,
    );
    }

  static Future<List<Map<String, dynamic>>> getMembers({
    required String workspaceId,
    required String channelId,
  }) async {
    final token = await AuthService.getAccessToken();

    final result = await ApiService.getList(
      '/workspaces/$workspaceId/channels/$channelId/members',
      token: token,
    );

    return result
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }


  static Future<void> leaveChannel({
    required String workspaceId,
    required String channelId,
  }) async {
    final token = await AuthService.getAccessToken();

    await ApiService.post(
      '/workspaces/$workspaceId/channels/$channelId/leave',
      {},
      token: token,
    );
  }

  static Future<void> removeMember({
    required String workspaceId,
    required String channelId,
    required String userId,
  }) async {
    final token = await AuthService.getAccessToken();

    await ApiService.delete(
      '/workspaces/$workspaceId/channels/$channelId/members/$userId',
      token: token,
    );
  }
}
