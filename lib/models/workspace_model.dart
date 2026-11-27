class WorkspaceModel {
  final String id;
  final String name;
  final String? description;
  final String role;
  final int memberCount;

  const WorkspaceModel({
    required this.id,
    required this.name,
    this.description,
    required this.role,
    this.memberCount = 0,
  });

  factory WorkspaceModel.fromJson(Map<String, dynamic> json) {
    return WorkspaceModel(
      id: json['id'].toString(),
      name: json['name'] ?? '',
      description: json['description'],
      role: json['role'] ?? 'member',
      memberCount: (json['member_count'] as num?)?.toInt() ?? 0,
    );
  }
}
