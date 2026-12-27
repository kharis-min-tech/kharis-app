import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import 'package:kharis_app/features/onboarding/data/api_auth_repository.dart';
import 'package:kharis_app/features/onboarding/data/api_service.dart';
import 'package:kharis_app/shared/models/user.dart';
import 'package:kharis_app/shared/network/api_error.dart';
import 'package:kharis_app/shared/providers/auth_provider.dart';

/// Why a profile photo upload failed, worded for the member.
class AvatarUploadException implements Exception {
  const AvatarUploadException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Step one of setting a profile photo: uploads the image to the Kharis API
/// (`POST users/me/profile-image`, multipart field `file`) and returns its
/// URL. The upload alone saves nothing: step two is
/// `PATCH users/me {imageUrl}` ([ProfilePhotoSaver] does both).
///
/// Goes through the signed-in client, so a 401 ends the session like any
/// other signed-in request ([ApiError]).
class AvatarUploader {
  AvatarUploader({required this._api});

  final AuthApi _api;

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
    try {
      final response = await _api.uploadProfileImage(
        FormData.fromMap({
          'file': MultipartFile.fromBytes(
            bytes,
            filename: 'profile.$ext',
            contentType: DioMediaType('image', subtype),
          ),
        }),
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
    switch (e.response?.statusCode) {
      case 401:
        return ApiError.sessionExpired;
      case 413:
        return 'That photo is too large. Choose one under 5 MB.';
      case 415:
        return 'Choose a JPEG, PNG, GIF or WebP photo.';
    }
    return ApiError.describe(
      e,
      fallback: 'The photo could not be uploaded. Please try again.',
    );
  }
}

/// Both steps of setting a profile photo: upload, then save the returned URL
/// on the profile with `PATCH users/me {imageUrl}`.
class ProfilePhotoSaver {
  ProfilePhotoSaver({required this._uploader, required this._auth});

  final AvatarUploader _uploader;
  final ApiAuthRepository _auth;

  /// Uploads [bytes] and saves the URL on the profile. Returns the saved
  /// profile. Throws [AvatarUploadException] when the upload fails (and
  /// nothing is saved), or the auth exceptions when saving fails.
  Future<User> save(Uint8List bytes) async {
    final url = await _uploader.upload(bytes);
    return _auth.updateProfile(photoUrl: url);
  }
}

final avatarUploaderProvider = Provider<AvatarUploader>(
  (ref) => AvatarUploader(api: ref.watch(authApiProvider)),
);

final profilePhotoSaverProvider = Provider<ProfilePhotoSaver>(
  (ref) => ProfilePhotoSaver(
    uploader: ref.watch(avatarUploaderProvider),
    auth: ref.watch(apiAuthRepositoryProvider),
  ),
);

/// Where a new profile photo comes from.
enum PhotoSource { library, camera }

/// Lets the member pick a photo, returning its bytes, or null if they
/// cancel.
typedef PhotoPicker = Future<Uint8List?> Function(PhotoSource source);

/// Picks a photo, scales it to at most 1024 px and turns it into a JPEG, so
/// HEIC photos (the iPhone default, and some Android cameras) upload too and
/// uploads stay well under the API's 5 MB limit.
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
    if (file == null) return null;
    return toUploadableJpeg(await file.readAsBytes());
  };
});

/// [bytes] as a JPEG no larger than 1024 px on its shorter side. Falls back
/// to [bytes] where the platform cannot convert (web, tests); the upload
/// then refuses anything that is not JPEG, PNG, GIF or WebP.
Future<Uint8List> toUploadableJpeg(Uint8List bytes) async {
  if (kIsWeb) return bytes;
  try {
    final jpeg = await FlutterImageCompress.compressWithList(
      bytes,
      minWidth: 1024,
      minHeight: 1024,
      quality: 85,
      format: CompressFormat.jpeg,
    );
    return jpeg.isEmpty ? bytes : jpeg;
  } catch (e) {
    debugPrint('[photo] JPEG conversion skipped: $e');
    return bytes;
  }
}
