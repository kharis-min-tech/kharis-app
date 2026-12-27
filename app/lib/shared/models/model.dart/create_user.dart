/// What the sign-up form sends to `POST auth/register`. There is no role:
/// the API decides it.
class CreateUserModel {
  final String? email;
  final String password;
  final String displayName;
  final String? firstName;
  final String? lastName;

  CreateUserModel({
    required this.email,
    required this.password,
    required this.displayName,
    this.firstName,
    this.lastName,
  });

  factory CreateUserModel.fromJson(Map<String, dynamic> json) =>
      CreateUserModel(
        email: json["email"],
        password: json["password"],
        displayName: json["displayName"],
        firstName: json["firstName"],
        lastName: json["lastName"],
      );

  Map<String, dynamic> toJson() => {
    "email": email,
    "displayName": displayName,
    "password": password,
    "firstName": ?firstName,
    "lastName": ?lastName,
  };
}
