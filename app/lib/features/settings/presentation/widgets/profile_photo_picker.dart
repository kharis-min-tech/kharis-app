import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:kharis_app/features/settings/data/avatar_upload.dart';
import 'package:kharis_app/ui/components/components.dart';

/// What [chooseProfilePhoto] came back with.
sealed class PhotoPick {
  const PhotoPick();
}

/// A photo, ready to upload: a JPEG, PNG, GIF or WebP under 5 MB.
class PhotoPicked extends PhotoPick {
  const PhotoPicked(this.bytes);
  final Uint8List bytes;
}

/// The member chose "Remove photo".
class PhotoRemoved extends PhotoPick {
  const PhotoRemoved();
}

enum _PhotoAction { library, camera, remove }

/// Offers "Choose from library", "Take a photo" and, when [hasPhoto],
/// "Remove photo", then picks. Null when the member cancels, or when the
/// photo cannot be used (they are told why). Used by sign-up and Edit
/// profile; neither uploads until the member saves.
Future<PhotoPick?> chooseProfilePhoto(
  BuildContext context,
  WidgetRef ref, {
  required bool hasPhoto,
}) async {
  final choice = await showKBottomSheet<_PhotoAction>(
    context: context,
    title: 'Profile photo',
    builder: (sheet) => KListGroup(
      children: [
        KListRow(
          key: const ValueKey('photo-choose'),
          leading: const KIcon(KIcons.image),
          title: 'Choose from library',
          onTap: () => Navigator.of(sheet).pop(_PhotoAction.library),
        ),
        KListRow(
          key: const ValueKey('photo-take'),
          leading: const KIcon(KIcons.camera),
          title: 'Take a photo',
          onTap: () => Navigator.of(sheet).pop(_PhotoAction.camera),
        ),
        if (hasPhoto)
          KListRow(
            key: const ValueKey('photo-remove'),
            leading: const KIcon(KIcons.trash),
            title: 'Remove photo',
            onTap: () => Navigator.of(sheet).pop(_PhotoAction.remove),
          ),
      ],
    ),
  );
  if (choice == null || !context.mounted) return null;
  if (choice == _PhotoAction.remove) return const PhotoRemoved();

  final source = choice == _PhotoAction.camera
      ? PhotoSource.camera
      : PhotoSource.library;
  final messenger = ScaffoldMessenger.of(context);
  final k = context.k;
  void fail(String message) => messenger.showSnackBar(
    SnackBar(
      content: Text(message, style: KharisText.body.copyWith(color: k.onError)),
      backgroundColor: k.error,
    ),
  );

  final Uint8List? bytes;
  try {
    bytes = await ref.read(photoPickerProvider)(source);
  } catch (_) {
    // Most often a refused camera or photo library permission.
    fail(
      source == PhotoSource.camera
          ? 'Could not open the camera. Check Kharis may use it in Settings.'
          : 'Could not open your photos. Check Kharis may use them in '
                'Settings.',
    );
    return null;
  }
  if (bytes == null) return null;
  if (bytes.length > AvatarUploader.maxBytes) {
    fail('That photo is too large. Choose one under 5 MB.');
    return null;
  }
  if (AvatarUploader.imageTypeOf(bytes) == null) {
    fail('Choose a JPEG, PNG, GIF or WebP photo.');
    return null;
  }
  return PhotoPicked(bytes);
}

/// The letter shown when there is no photo: the name's first, else the
/// email's.
String profileInitialOf(String name, String email) {
  final source = name.trim().isNotEmpty ? name.trim() : email.trim();
  return source.isEmpty ? '?' : source.characters.first;
}

/// The member's photo in a circle with a camera badge; tap to change it.
/// Shows the picked photo at once and a spinner over it while it uploads.
class ProfileAvatarPicker extends StatelessWidget {
  const ProfileAvatarPicker({super.key,
    required this.photoUrl,
    required this.preview,
    required this.initial,
    required this.uploading,
    required this.onTap,
  });

  final String photoUrl;
  final Uint8List? preview;
  final String initial;
  final bool uploading;
  final VoidCallback onTap;

  static const double _size = 104;
  static const double _badge = 34;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final fallback = KAvatar(initial: initial, size: _size);
    final bytes = preview;
    final Widget photo;
    if (bytes != null) {
      photo = Image.memory(bytes, fit: BoxFit.cover, gaplessPlayback: true);
    } else if (photoUrl.isNotEmpty) {
      photo = CachedNetworkImage(
        imageUrl: photoUrl,
        fit: BoxFit.cover,
        placeholder: (_, _) => fallback,
        errorWidget: (_, _, _) => fallback,
      );
    } else {
      photo = fallback;
    }

    return Semantics(
      button: true,
      label: uploading ? 'Uploading profile photo' : 'Change profile photo',
      child: GestureDetector(
        key: const ValueKey('profile-photo'),
        onTap: uploading ? null : onTap,
        child: SizedBox(
          width: _size,
          height: _size,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              ExcludeSemantics(
                child: ClipOval(
                  child: SizedBox.square(dimension: _size, child: photo),
                ),
              ),
              if (uploading)
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: k.scrim,
                      shape: BoxShape.circle,
                    ),
                    child: Center(
                      child: SizedBox.square(
                        dimension: 28,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: k.onPrimary,
                        ),
                      ),
                    ),
                  ),
                ),
              Positioned(
                right: -2,
                bottom: -2,
                child: Container(
                  width: _badge,
                  height: _badge,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: k.primary,
                    shape: BoxShape.circle,
                    border: Border.all(color: k.bg, width: 3),
                  ),
                  child: KIcon(KIcons.camera, size: 16, color: k.onPrimary),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

