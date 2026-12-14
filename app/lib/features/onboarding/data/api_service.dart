import 'package:dio/dio.dart';
import 'package:kharis_app/core/constants/api_config.dart';
import 'package:kharis_app/shared/models/model.dart/create_user.dart';
import 'package:kharis_app/shared/network/network_request.dart';

class OnboardingApiService {
  final HttpService http;

  OnboardingApiService({required this.http});

  Future<Response> createUser({required CreateUserModel user}) async {
    return http.post(AppURL.registerUser, data: user.toJson());
  }

  Future<Response> loginUser({
    required String email,
    required String password,
  }) async {
    return http.post(
      AppURL.loginUser,
      data: {"email": email, "password": password},
    );
  }
}
