import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kharis_app/core/constants/api_config.dart';
import 'package:kharis_app/features/onboarding/data/api_auth_repository.dart';
import 'package:kharis_app/features/onboarding/data/api_service.dart';
import 'package:kharis_app/features/settings/data/avatar_upload.dart';
import 'package:kharis_app/shared/network/network_request.dart';

/// A JPEG's first bytes, which is all the type check reads.
final _jpeg = Uint8List.fromList([0xff, 0xd8, 0xff, 0xe0, 1, 2, 3, 4]);

const _imageUrl =
    'https://images.kharis.org/profile-images/ae59976e-0e25-4884-9eac-c1288bd1b416.jpg';

/// Answers each path with its routed status and body, and records requests
/// in order.
class _FakeNetwork implements HttpClientAdapter {
  final routes = <String, (int, Object?)>{};
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    // Drain the body so multipart streams complete.
    await requestStream?.drain<void>();
    final (status, body) =
        routes[options.uri.path] ?? (200, {'status': true, 'data': null});
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Map<String, Object?> _user({String? imageUrl}) => {
  'id': 'u-1',
  'email': 'grace@kharis.org',
  'displayName': 'Grace',
  'isEmailVerified': false,
  'imageUrl': ?imageUrl,
  'createdAt': '2026-12-01T00:00:00.000Z',
};

void main() {
  late _FakeNetwork network;
  late ApiAuthRepository auth;
  late ProfilePhotoSaver saver;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    network = _FakeNetwork()
      ..routes['/api/auth/register'] = (
        201,
        {
          'status': true,
          'message': 'User created successfully',
          'data': {'token': 'tok-new', 'user': _user()},
        },
      )
      ..routes['/api/users/me/profile-image'] = (
        200,
        {
          'status': true,
          'message': 'Profile image uploaded successfully',
          'data': {'url': _imageUrl},
        },
      )
      ..routes['/api/users/me'] = (
        200,
        {'status': true, 'data': _user(imageUrl: _imageUrl)},
      );
    final api = AuthApi(
      http: HttpService(baseUrl: AppURL.baseUrl, adapter: network),
      authorizedHttp: HttpService(
        baseUrl: AppURL.baseUrl,
        hasAuthorization: true,
        adapter: network,
      ),
    );
    // The real store: the token goes to secure storage, where the signed-in
    // client reads it.
    auth = ApiAuthRepository(api: api, store: DeviceAuthSessionStore());
    saver = ProfilePhotoSaver(
      uploader: AvatarUploader(api: api),
      auth: auth,
    );
  });
  tearDown(() => auth.dispose());

  Future<void> signUp() => auth.register(
    email: 'grace@kharis.org',
    password: 'secret12',
    displayName: 'Grace',
  );

  List<String> calls() => [
    for (final r in network.requests) '${r.method} ${r.uri.path}',
  ];

  test('sign-up uploads with the new token, then saves imageUrl', () async {
    await signUp();
    final user = await saver.save(_jpeg);

    expect(calls(), [
      'POST /api/auth/register',
      'POST /api/users/me/profile-image',
      'PATCH /api/users/me',
    ]);
    final upload = network.requests[1];
    final patch = network.requests[2];
    // Step one carries the token register just returned.
    expect(upload.headers['Authorization'], 'Bearer tok-new');
    // Step two saves the URL step one returned; the upload alone saved
    // nothing.
    expect(patch.data, {'imageUrl': _imageUrl});
    expect(patch.headers['Authorization'], 'Bearer tok-new');
    expect(user.photoUrl, _imageUrl);
  });

  test('the upload is multipart with the image as "file"', () async {
    await signUp();
    await saver.save(_jpeg);

    final upload = network.requests[1];
    final form = upload.data as FormData;
    expect(form.files.single.key, 'file');
    expect(form.files.single.value.filename, 'profile.jpg');
    expect(form.files.single.value.contentType.toString(), 'image/jpeg');
    // The client must not replace the boundary the server needs.
    expect(
      upload.headers[Headers.contentTypeHeader] ?? upload.contentType,
      startsWith('multipart/form-data; boundary='),
    );
  });

  test('a failed upload saves nothing', () async {
    await signUp();
    network.routes['/api/users/me/profile-image'] = (
      413,
      {'status': false, 'message': 'File is larger than 5MB'},
    );

    await expectLater(
      saver.save(_jpeg),
      throwsA(
        isA<AvatarUploadException>().having(
          (e) => e.message,
          'message',
          'That photo is too large. Choose one under 5 MB.',
        ),
      ),
    );
    expect(calls(), isNot(contains('PATCH /api/users/me')));
  });

  test(
    'anything but JPEG, PNG, GIF or WebP is refused before sending',
    () async {
      await signUp();
      network.requests.clear();

      await expectLater(
        saver.save(Uint8List.fromList(utf8.encode('<svg></svg>'))),
        throwsA(isA<AvatarUploadException>()),
      );
      expect(network.requests, isEmpty);
    },
  );

  test('over 5 MB is refused before sending', () async {
    await signUp();
    network.requests.clear();
    final big = Uint8List(AvatarUploader.maxBytes + 1)..setAll(0, _jpeg);

    await expectLater(saver.save(big), throwsA(isA<AvatarUploadException>()));
    expect(network.requests, isEmpty);
  });

  test('imageTypeOf knows the four accepted types', () {
    expect(AvatarUploader.imageTypeOf(_jpeg), ('jpeg', 'jpg'));
    expect(
      AvatarUploader.imageTypeOf(
        Uint8List.fromList([0x89, 0x50, 0x4e, 0x47, 0, 0]),
      ),
      ('png', 'png'),
    );
    expect(
      AvatarUploader.imageTypeOf(
        Uint8List.fromList([0x47, 0x49, 0x46, 0x38, 0x39, 0x61]),
      ),
      ('gif', 'gif'),
    );
    expect(
      AvatarUploader.imageTypeOf(
        Uint8List.fromList([
          0x52, 0x49, 0x46, 0x46, 0, 0, 0, 0, 0x57, 0x45, 0x42, 0x50, //
        ]),
      ),
      ('webp', 'webp'),
    );
    // HEIC ("ftypheic") must have been converted to JPEG first.
    expect(
      AvatarUploader.imageTypeOf(
        Uint8List.fromList([0, 0, 0, 0x18, 0x66, 0x74, 0x79, 0x70, 0x68]),
      ),
      isNull,
    );
  });
}
