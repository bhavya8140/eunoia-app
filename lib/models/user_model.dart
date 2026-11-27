class UserModel {
  final String id;
  final String email;
  final String username;
  final String displayName;
  final bool isActive;

  const UserModel({
    required this.id,
    required this.email,
    required this.username,
    required this.displayName,
    required this.isActive,
  });

  factory UserModel.fromJson(Map<String, dynamic> json) {
    return UserModel(
      id: json['id'].toString(),
      email: json['email'] ?? '',
      username: json['username'] ?? '',
      displayName: json['display_name'] ?? '',
      isActive: json['is_active'] ?? false,
    );
  }
}
