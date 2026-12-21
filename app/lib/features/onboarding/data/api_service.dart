import 'dart:io';

import 'package:dio/dio.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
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

class AuthApiService {
  final HttpService http;

  AuthApiService({required this.http});

  Future<Response> deleteUser() async {
    return http.delete(AppURL.user);
  }

  Future<Response> addDeviceToken() async {
    final token = await FirebaseMessaging.instance.getToken();
    return http.post(
      AppURL.deviceToken,
      data: {
        "deviceToken": token,
        "platform": Platform.isAndroid ? "android" : "ios",
      },
    );
  }

  Future<Response> removeDeviceToken() async {
    return http.delete(AppURL.deviceToken);
  }
}
