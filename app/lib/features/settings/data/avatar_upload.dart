import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import 'package:kharis_app/core/constants/api_config.dart';
import 'package:kharis_app/features/onboarding/data/api_auth_repository.dart';
import 'package:kharis_app/shared/providers/auth_provider.dart';

/// Why a profile photo upload failed, worded for the member.
class AvatarUploadException implements Exception {
  const AvatarUploadException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Uploads profile photos to the Kharis API (`POST users/me/profile-image`,
/// stored on Cloudflare) and returns their public URL. The caller saves that
/// URL on the profile with `PATCH users/me`.
class AvatarUploader {
  AvatarUploader({required this._store, Dio? dio, String? url})
    : _url = url ?? '${AppURL.baseUrl}${AppURL.profileImage}',
      _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 15),
              sendTimeout: const Duration(seconds: 60),
              receiveTimeout: const Duration(seconds: 30),
            ),
          );

  final AuthSessionStore _store;
  final Dio _dio;
  final String _url;

  /// The largest photo the API takes.
  static const maxBytes = 5 * 1024 * 1024;

  /// The image type of [bytes] from their first bytes, as
  /// (subtype, file extension), or null for anything the API refuses.
  static (String, String)? imageTypeOf(Uint8List bytes) {
    bool at(int i, List<int> values) =>
        bytes.length >= i + values.length &&
        [
          for (var j = 0; j < values.length; j++) bytes[i + j] == values[j],
        ].every((same) => same);
    if (at(0, [0xff, 0xd8, 0xff])) return ('jpeg', 'jpg');
    if (at(0, [0x89, 0x50, 0x4e, 0x47])) return ('png', 'png');
    if (at(0, [0x47, 0x49, 0x46, 0x38])) return ('gif', 'gif');
    if (at(0, [0x52, 0x49, 0x46, 0x46]) && at(8, [0x57, 0x45, 0x42, 0x50])) {
      return ('webp', 'webp');
    }
    return null;
  }

  /// Uploads [bytes] (a JPEG, PNG, GIF or WebP image) and returns its URL.
  Future<String> upload(Uint8List bytes) async {
    if (bytes.isEmpty) {
      throw const AvatarUploadException('That photo could not be read.');
    }
    if (bytes.length > maxBytes) {
      throw const AvatarUploadException(
        'That photo is too large. Choose one under 5 MB.',
      );
    }
    final type = imageTypeOf(bytes);
    if (type == null) {
      throw const AvatarUploadException(
        'Choose a JPEG, PNG, GIF or WebP photo.',
      );
    }
    final (subtype, ext) = type;
    // The endpoint is public, but the session is sent when there is one.
    final token = await _store.readToken();
    try {
      final response = await _dio.post<Object?>(
        _url,
        data: FormData.fromMap({
          'file': MultipartFile.fromBytes(
            bytes,
            filename: 'profile.$ext',
            contentType: DioMediaType('image', subtype),
          ),
        }),
        options: Options(
          headers: {
            if (token != null && token.isNotEmpty)
              'Authorization': 'Bearer $token',
          },
          responseType: ResponseType.json,
        ),
      );
      final body = response.data;
      final data = body is Map ? body['data'] : null;
      final url = data is Map ? data['url'] : null;
      if (url is String && url.startsWith('http')) return url;
      throw const AvatarUploadException(
        'The photo could not be uploaded. Please try again.',
      );
    } on DioException catch (e) {
      throw AvatarUploadException(_messageFor(e));
    }
  }

  static String _messageFor(DioException e) {
    final status = e.response?.statusCode;
    final body = e.response?.data;
    final message = body is Map ? body['message'] : null;
    if (status == 401) {
      return 'Your session has expired. Please sign in again.';
    }
    if (status == 413) {
      return 'That photo is too large. Choose one under 5 MB.';
    }
    if (status == 415) return 'Choose a JPEG, PNG, GIF or WebP photo.';
    if (status != null && status >= 400 && status < 500 && message is String) {
      return message;
    }
    return switch (e.type) {
      DioExceptionType.connectionError ||
      DioExceptionType.connectionTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout =>
        'No internet connection. Check it and try again.',
      _ => 'The photo could not be uploaded. Please try again.',
    };
  }
}

final avatarUploaderProvider = Provider<AvatarUploader>(
  (ref) => AvatarUploader(store: ref.watch(authSessionStoreProvider)),
);

/// Where a new profile photo comes from.
enum PhotoSource { library, camera }

/// Lets the member pick a photo, returning its bytes, or null if they
/// cancel. Picked photos are scaled to at most 1024 px and recompressed, so
/// uploads stay small.
typedef PhotoPicker = Future<Uint8List?> Function(PhotoSource source);

final photoPickerProvider = Provider<PhotoPicker>((ref) {
  final picker = ImagePicker();
  return (source) async {
    final file = await picker.pickImage(
      source: source == PhotoSource.camera
          ? ImageSource.camera
          : ImageSource.gallery,
      preferredCameraDevice: CameraDevice.front,
      maxWidth: 1024,
      maxHeight: 1024,
      imageQuality: 85,
      requestFullMetadata: false,
    );
    return file?.readAsBytes();
  };
});
