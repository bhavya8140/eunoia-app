class ChannelModel {
  final String id;
  final String workspaceId;
  final String name;
  final String? description;
  final bool isPrivate;

  ChannelModel({
    required this.id,
    required this.workspaceId,
    required this.name,
    this.description,
    required this.isPrivate,
  });

  factory ChannelModel.fromJson(Map<String, dynamic> json) {
    return ChannelModel(
      id: json['id'].toString(),
      workspaceId: json['workspace_id'].toString(),
      name: json['name'] as String,
      description: json['description'] as String?,
      isPrivate: json['is_private'] == true,
    );
  }
}
