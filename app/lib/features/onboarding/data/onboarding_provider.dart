import 'dart:developer';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kharis_app/core/configs/app_startup.dart';
import 'package:kharis_app/core/constants/api_config.dart';
import 'package:kharis_app/features/onboarding/data/api_service.dart';
import 'package:kharis_app/shared/models/model.dart/create_user.dart';
import 'package:kharis_app/shared/models/user.dart';
import 'package:kharis_app/shared/network/network_request.dart';
import 'package:kharis_app/shared/storage.dart';

// Dependency injection
final onboardingApiServiceProvider = Provider<OnboardingApiService>((ref) {
  return OnboardingApiService(http: HttpService(baseUrl: AppURL.baseUrl));
});

// State management
final onboardingProvider = AsyncNotifierProvider<OnboardingNotifier, Response?>(
  OnboardingNotifier.new,
);

class OnboardingNotifier extends AsyncNotifier<Response?> {
  @override
  Response? build() {
    return null;
  }

  Future<void> createUser({required CreateUserModel user}) async {
    state = const AsyncLoading();

    try {
      final service = ref.read(onboardingApiServiceProvider);

      final response = await service.createUser(user: user);
      var data = response.data["data"];
      User userData = User.fromJson(data["user"]);
      // save user data to local storage
      LocalStorageUtils.saveObject<User>(AppConstants.userObject, userData);
      LocalStorageUtils.write(AppConstants.identifier, user.email!);
      LocalStorageUtils.write(AppConstants.userPassword, user.password);

      var accessToken = data["token"];
      log("Access Token: $accessToken");
      UserTokenManager.insertAccessToken(
        accessToken,
      ); // Save User Token on device
      // await addWebSocket();
      LocalStorageUtils.write(AppConstants.userToken, accessToken);
      getIt.registerSingleton<User>(userData);
      state = AsyncData(response);
    } on DioException catch (e) {
      state = AsyncError(networkErrorHandler(e), StackTrace.current);
    } catch (e, stackTrace) {
      state = AsyncError(e, stackTrace);
    }
  }

  Future<void> login({required String email, required String password}) async {
    state = const AsyncLoading();

    try {
      final service = ref.read(onboardingApiServiceProvider);

      final response = await service.loginUser(
        email: email,
        password: password,
      );
      var data = response.data["data"];
      User user = User.fromJson(data["user"]);
      // save user data to local storage
      LocalStorageUtils.saveObject<User>(AppConstants.userObject, user);
      LocalStorageUtils.write(AppConstants.identifier, email);
      LocalStorageUtils.write(AppConstants.userPassword, password);
      // getRegisteredAddress(user.addressBook ?? []);
      var accessToken = data["token"];
      log("Access Token: $accessToken");
      UserTokenManager.insertAccessToken(
        accessToken,
      ); // Save User Token on device
      // await addWebSocket();
      LocalStorageUtils.write(AppConstants.userToken, accessToken);
      getIt.registerSingleton<User>(user);
      state = AsyncData(response);
    } on DioException catch (e) {
      state = AsyncError(networkErrorHandler(e), StackTrace.current);
    } catch (e, stackTrace) {
      state = AsyncError(e, stackTrace);
    }
  }
}
