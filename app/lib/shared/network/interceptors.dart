import 'package:dio/dio.dart';
import 'package:kharis_app/shared/storage.dart';

enum HeaderContentType { formType, jsonType }

class HeaderInterceptor extends Interceptor {
  final bool hasToken;
  final HeaderContentType contentType;
  final Dio dio;

  HeaderInterceptor({
    required this.hasToken,
    this.contentType = HeaderContentType.jsonType,
    required this.dio,
  });

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    if (hasToken) {
      final token = await UserTokenManager.getAccessToken();
      if (token != null && token.isNotEmpty) {
        options.headers["Authorization"] = "Bearer $token";
      }
    }
    // Form data sets its own Content-Type, with the boundary the server
    // needs to read it; overwriting it would break the upload.
    if (options.data is! FormData) {
      options.headers["Content-Type"] =
          contentType == HeaderContentType.jsonType
          ? "application/json"
          : "multipart/form-data";
    }
    return super.onRequest(options, handler);
  }
}
