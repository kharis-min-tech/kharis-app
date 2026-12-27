import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kharis_app/shared/models/model.dart/create_user.dart';
import 'package:kharis_app/shared/models/user.dart';
import 'package:kharis_app/shared/providers/auth_provider.dart';

/// Sign-in and sign-up for the login and register screens, which listen to
/// it for loading, error and success. The session itself is kept by
/// [authRepositoryProvider]; [currentUserProvider] follows it.
final onboardingProvider = AsyncNotifierProvider<OnboardingNotifier, User?>(
  OnboardingNotifier.new,
);

class OnboardingNotifier extends AsyncNotifier<User?> {
  @override
  User? build() => null;

  Future<void> createUser({required CreateUserModel user}) async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(
      () => ref
          .read(authRepositoryProvider)
          .register(
            email: user.email ?? '',
            password: user.password,
            displayName: user.displayName,
            firstName: user.firstName,
            lastName: user.lastName,
          ),
    );
  }

  Future<void> login({required String email, required String password}) async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(
      () => ref.read(authRepositoryProvider).login(email, password),
    );
  }
}
