import 'package:kharis_app/shared/models/base.dart';

/// Immutable user model used throughout the Kharis app.
///
/// [role] is one of: 'member' | 'guest' | 'new_here'
class User extends BaseModel {
  User({
    required this.id,
    required this.email,
    required this.displayName,
    this.firstName,
    this.lastName,
    this.role,
    this.branch,
    this.photoUrl,
    this.phone,
    this.dob,
    this.isEmailVerified,
    required this.createdAt,
  });

  final String id;
  final String email;
  final String displayName;

  /// Optional legal name parts, as the Kharis API stores them.
  final String? firstName;
  final String? lastName;
  final String? role;
  final String? branch;
  final String? photoUrl;

  /// Optional contact number, collected post-signup via Edit Profile.
  final String? phone;

  /// Optional date of birth; drives birthday greetings.
  final DateTime? dob;

  /// Whether the member confirmed their email with the code sent at
  /// sign-up. Null when unknown (guests, older saved profiles).
  final bool? isEmailVerified;
  final DateTime createdAt;

  /// True only when the API says the email is not verified yet.
  bool get needsEmailVerification => isEmailVerified == false;

  @override
  Map<String, dynamic> toJson() => {
    'id': id,
    'email': email,
    'displayName': displayName,
    'firstName': firstName,
    'lastName': lastName,
    'role': role,
    'branch': branch,
    'photoUrl': photoUrl,
    'phone': phone,
    'dob': dob?.toIso8601String(),
    'isEmailVerified': isEmailVerified,
    'createdAt': createdAt.toIso8601String(),
  };

  factory User.fromJson(Map<String, dynamic> json) => User(
    id: json['id'] as String,
    email: json['email'] as String,
    displayName: json['displayName'] as String,
    firstName: json['firstName'] as String?,
    lastName: json['lastName'] as String?,
    role: json['role'] as String?,
    branch: json['branch'] as String?,
    photoUrl: json['photoUrl'] as String?,
    phone: json['phone'] as String?,
    dob: json['dob'] == null ? null : DateTime.parse(json['dob'] as String),
    isEmailVerified: json['isEmailVerified'] as bool?,
    createdAt: json['createdAt'] == null
        ? DateTime.now()
        : DateTime.parse(json['createdAt'] as String),
  );

  User copyWith({
    String? id,
    String? email,
    String? displayName,
    String? firstName,
    String? lastName,
    String? role,
    String? branch,
    String? photoUrl,
    String? phone,
    DateTime? dob,
    bool? isEmailVerified,
    DateTime? createdAt,
  }) => User(
    id: id ?? this.id,
    email: email ?? this.email,
    displayName: displayName ?? this.displayName,
    firstName: firstName ?? this.firstName,
    lastName: lastName ?? this.lastName,
    role: role ?? this.role,
    branch: branch ?? this.branch,
    photoUrl: photoUrl ?? this.photoUrl,
    phone: phone ?? this.phone,
    dob: dob ?? this.dob,
    isEmailVerified: isEmailVerified ?? this.isEmailVerified,
    createdAt: createdAt ?? this.createdAt,
  );

  @override
  String toString() => 'User(id: $id, email: $email, role: $role)';
}
