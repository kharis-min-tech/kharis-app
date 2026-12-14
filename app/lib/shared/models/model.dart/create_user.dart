class CreateUserModel {
  final String? email;
  final String password;
  final String displayName;
  final String role;

  CreateUserModel({
    required this.email,
    required this.password,
    required this.displayName,
    required this.role,
  });

  factory CreateUserModel.fromJson(Map<String, dynamic> json) =>
      CreateUserModel(
        email: json["email"],
        password: json["password"],
        displayName: json["displayName"],
        role: json["role"],
      );

  Map<String, dynamic> toJson() => {
    "email": email,
    "displayName": displayName,
    "password": password,
    "role": role,
  };
}
