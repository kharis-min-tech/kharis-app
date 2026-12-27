import 'dart:developer';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:kharis_app/core/constants/api_config.dart';
import 'api_error.dart';
import 'interceptors.dart';

class HttpService {
  Dio? _dio;
  final String baseUrl;
  final bool hasAuthorization;
  final bool isFormType;

  /// [adapter] replaces the network, for tests.
  HttpService({
    required this.baseUrl,
    this.hasAuthorization = false,
    this.isFormType = false,
    @visibleForTesting HttpClientAdapter? adapter,
  }) {
    _dio = Dio(
      BaseOptions(
        baseUrl: baseUrl,
        connectTimeout: Duration(seconds: 30),
        receiveTimeout: Duration(seconds: 25),
      ),
    );
    if (adapter != null) _dio!.httpClientAdapter = adapter;
    _interceptorsInit();
  }
  static const int timeoutDuration = 1;

  Future<Response> getRequest(
    String urlEndPoint, {
    Map<String, dynamic>? queryParameters,
  }) async {
    Response response;
    log(AppURL.baseUrl + urlEndPoint);
    response = await _dio!
        .get(urlEndPoint, queryParameters: queryParameters)
        .timeout(const Duration(minutes: timeoutDuration));
    return response;
  }

  Future<Response> post(
    String urlEndpoint, {
    data,
    Map<String, dynamic>? queryParameters,
  }) async {
    Response response;
    log(AppURL.baseUrl + urlEndpoint);
    response = await _dio!
        .post(urlEndpoint, data: data, queryParameters: queryParameters)
        .timeout(const Duration(minutes: timeoutDuration));
    return response;
  }

  Future<Response> put(
    String urlEndpoint, {
    data,
    Map<String, dynamic>? queryParameters,
  }) async {
    Response response;
    log(AppURL.baseUrl + urlEndpoint);
    response = await _dio!
        .put(urlEndpoint, data: data, queryParameters: queryParameters)
        .timeout(const Duration(minutes: timeoutDuration));

    return response;
  }

  Future<Response> delete(
    String urlEndpoint, {
    data,
    Map<String, dynamic>? queryParameters,
  }) async {
    Response response;
    log(AppURL.baseUrl + urlEndpoint);
    response = await _dio!
        .delete(urlEndpoint, data: data, queryParameters: queryParameters)
        .timeout(const Duration(minutes: timeoutDuration));

    return response;
  }

  Future<Response> patch(
    String urlEndpoint, {
    data,
    Map<String, dynamic>? queryParameters,
  }) async {
    Response response;
    log(AppURL.baseUrl + urlEndpoint);
    response = await _dio!
        .patch(urlEndpoint, data: data, queryParameters: queryParameters)
        .timeout(const Duration(minutes: timeoutDuration));

    return response;
  }

  void _interceptorsInit() {
    _dio!.interceptors.add(
      HeaderInterceptor(
        hasToken: hasAuthorization,
        dio: _dio!,
        contentType: isFormType
            ? HeaderContentType.formType
            : HeaderContentType.jsonType,
      ),
    );
    // A signed-in request answering 401 means the sign-in is no longer
    // valid; see ApiError.
    if (hasAuthorization) {
      _dio!.interceptors.add(SessionExpiryInterceptor(SessionExpiry.report));
    }
  }
}

extension ResponseExt on Response {
  bool get isSuccessful => statusCode! >= 200 && statusCode! < 300;
}

String errorDefaultMessage = "An error occurred";
// Error Handler Function
String networkErrorHandler(
  DioException error, {
  Function(DioException e)? onResponseError,
}) {
  switch (error.type) {
    case DioExceptionType.badResponse:
      if (onResponseError == null && error.response != null) {
        if (error.response?.statusCode == 500) {
          return errorDefaultMessage;
        }
        if (error.response?.statusCode == 422) {
          return error.response?.data["message"];
        }
        if (error.response?.statusCode == 503) {
          return errorDefaultMessage;
        }
        if (error.response?.statusCode == 400) {
          return error.response?.data["message"] ?? errorDefaultMessage;
        }
        if (error.response?.statusCode == 403) {
          return error.response?.data["message"] ?? errorDefaultMessage;
        }
        if (error.response?.statusCode == 404) {
          return error.response?.data["message"] ?? errorDefaultMessage;
        }
        if (error.response?.statusCode == 401) {
          return error.response?.data["message"] ?? errorDefaultMessage;
        }
        if (error.response?.statusCode == 423) {
          return error.response?.data["message"] ?? errorDefaultMessage;
        }
        if (error.response?.statusCode == 429) {
          return error.response?.data["message"] ?? errorDefaultMessage;
        }
        return error.response?.data.toString() ?? errorDefaultMessage;
      }
      return onResponseError!(error);
    case DioExceptionType.connectionTimeout:
      return "Kindly try again, poor internet connection";
    case DioExceptionType.sendTimeout:
      return "Kindly try again, poor internet connection";
    case DioExceptionType.receiveTimeout:
      return "Kindly try again, poor internet connection";
    case DioExceptionType.cancel:
      return "Request cancelled";
    case DioExceptionType.unknown:
      return "No internet connection";
    default:
      return errorDefaultMessage;
  }
}
