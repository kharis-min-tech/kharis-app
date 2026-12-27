import 'package:kharis_app/features/onboarding/data/api_auth_repository.dart';
import 'package:kharis_app/shared/models/user.dart';

/// One `updateProfile` call, with the fields it was given.
typedef ProfileUpdate = ({
  String? displayName,
  String? firstName,
  String? lastName,
  String? branch,
  String? photoUrl,
  String? phone,
  DateTime? dob,
});

/// Stands in for the Kharis API repository in widget tests: records profile
/// updates and answers with what the "API" kept.
class FakeApiAuth implements ApiAuthRepository {
  FakeApiAuth(this.profile);

  /// The member as the API holds them; updated by [updateProfile].
  User profile;

  final updates = <ProfileUpdate>[];
  int refreshes = 0;

  /// Thrown by [updateProfile] when set.
  Object? error;

  /// Fields the fake API ignores, like a deployment that does not store
  /// them: any of `photoUrl`, `phone`, `dob`, `branch`.
  Set<String> ignores = const {};

  /// Fields the fake API saves but leaves out of its PATCH answer, like a
  /// deployment whose update response is partial. `GET users/me`
  /// ([currentUser] after [refresh]) still has them.
  Set<String> answersWithout = const {};

  @override
  User? get currentUser => profile;

  @override
  Future<void> refresh() async => refreshes++;

  @override
  Future<User> updateProfile({
    String? displayName,
    String? firstName,
    String? lastName,
    String? branch,
    String? photoUrl,
    String? phone,
    DateTime? dob,
  }) async {
    updates.add((
      displayName: displayName,
      firstName: firstName,
      lastName: lastName,
      branch: branch,
      photoUrl: photoUrl,
      phone: phone,
      dob: dob,
    ));
    if (error != null) throw error!;
    String? cleared(String? v, String? old) =>
        v == null ? old : (v.isEmpty ? null : v);
    profile = User(
      id: profile.id,
      email: profile.email,
      role: profile.role,
      createdAt: profile.createdAt,
      displayName: displayName ?? profile.displayName,
      firstName: cleared(firstName, profile.firstName),
      lastName: cleared(lastName, profile.lastName),
      branch: ignores.contains('branch')
          ? profile.branch
          : cleared(branch, profile.branch),
      photoUrl: ignores.contains('photoUrl')
          ? profile.photoUrl
          : cleared(photoUrl, profile.photoUrl),
      phone: ignores.contains('phone')
          ? profile.phone
          : cleared(phone, profile.phone),
      dob: ignores.contains('dob') ? profile.dob : (dob ?? profile.dob),
    );
    if (answersWithout.isEmpty) return profile;
    return User(
      id: profile.id,
      email: profile.email,
      role: profile.role,
      createdAt: profile.createdAt,
      displayName: profile.displayName,
      firstName: profile.firstName,
      lastName: profile.lastName,
      branch: answersWithout.contains('branch') ? null : profile.branch,
      photoUrl: answersWithout.contains('photoUrl') ? null : profile.photoUrl,
      phone: answersWithout.contains('phone') ? null : profile.phone,
      dob: answersWithout.contains('dob') ? null : profile.dob,
    );
  }

  @override
  Future<void> registerDevice(String token) async {}

  @override
  bool get usesPasswordSignIn => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
