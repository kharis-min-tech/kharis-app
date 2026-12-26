import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:cached_network_image/cached_network_image.dart';

import 'package:kharis_app/features/onboarding/data/auth_repository.dart';
import 'package:kharis_app/features/onboarding/data/branch_repository.dart';
import 'package:kharis_app/features/settings/data/avatar_upload.dart';
import 'package:kharis_app/shared/models/user.dart';
import 'package:kharis_app/shared/providers/admin_provider.dart';
import 'package:kharis_app/shared/providers/auth_provider.dart';
import 'package:kharis_app/shared/providers/branch_provider.dart';
import 'package:kharis_app/shared/providers/campus_config_provider.dart';
import 'package:kharis_app/shared/widgets/branch_picker_sheet.dart';
import 'package:kharis_app/ui/components/components.dart';

import '../widgets/delete_account_flow.dart';
import 'settings_screen.dart' show kPrivacyPolicyUrl;

/// Whether [user] has an editable member profile. Guests and signed-out
/// sessions do not.
bool hasMemberProfile(User? user) =>
    user != null && user.role != 'guest' && user.email.isNotEmpty;

/// Lets a signed-in member edit their photo, display name, first and last
/// name, home branch, phone and birthday, saved to their Kharis account
/// (`PATCH users/me`) with Save. A picked photo is only previewed until
/// Save, which uploads it first ([AvatarUploader]) and then saves its URL
/// with the rest. The branch is held as its Kharis API id
/// (`Branch.apiId`), which is what the profile stores; once saved,
/// [setActiveBranch] moves this device (and its push topic) to it too.
/// Guests see a sign-in prompt instead of a form that cannot save.
class EditProfileScreen extends ConsumerStatefulWidget {
  const EditProfileScreen({super.key});

  @override
  ConsumerState<EditProfileScreen> createState() => _EditProfileScreenState();
}

/// Caps names without the visible counter `maxLength` would add.
final _nameLimit = [LengthLimitingTextInputFormatter(60)];

final _phonePattern = RegExp(r'^\+?[0-9 ()\-]{7,20}$');

String? _validatePhone(String? raw) {
  final value = raw?.trim() ?? '';
  if (value.isEmpty || _phonePattern.hasMatch(value)) return null;
  return 'Enter a phone number, e.g. +44 7700 900123';
}

/// `yyyy-MM-dd`, the form the API takes a birthday in.
String? _dateKey(DateTime? date) => date?.toIso8601String().substring(0, 10);

/// Joins [items] as "a", "a and b", "a, b and c".
String _joinAnd(List<String> items) => items.length <= 1
    ? items.join()
    : '${items.sublist(0, items.length - 1).join(', ')} and ${items.last}';

class _EditProfileScreenState extends ConsumerState<EditProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _firstNameController = TextEditingController();
  final _lastNameController = TextEditingController();
  final _phoneController = TextEditingController();
  DateTime? _dob;
  bool _saving = false;

  /// The photo URL the form holds: the profile's, one uploaded by an
  /// earlier Save attempt, or `''` once removed.
  String _photoUrl = '';

  /// A picked photo not uploaded yet; Save uploads it. Shown in the avatar
  /// meanwhile.
  Uint8List? _pendingPhoto;

  /// The photo picked on this form, shown in the avatar until the form is
  /// refilled, even once uploaded, so it does not flicker while the
  /// uploaded copy loads.
  Uint8List? _photoPreview;

  /// Whether Save is uploading [_pendingPhoto].
  bool _uploading = false;

  /// The home branch picked on this form, as its API id. Null until the
  /// member picks one; the row shows the current branch until then.
  String? _pickedBranchId;

  /// The profile the form was filled from; edits are measured against it.
  User? _original;

  List<TextEditingController> get _controllers => [
    _nameController,
    _firstNameController,
    _lastNameController,
    _phoneController,
  ];

  @override
  void initState() {
    super.initState();
    for (final c in _controllers) {
      c.addListener(_onEdited);
    }
    // Fill from the saved profile at once, then from the account: another
    // device may have changed it since this one last looked.
    unawaited(ref.read(apiAuthRepositoryProvider).refresh());
  }

  @override
  void dispose() {
    for (final c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }

  void _onEdited() => setState(() {});

  void _fill(User member) {
    _original = member;
    _nameController.text = member.displayName;
    _firstNameController.text = member.firstName ?? '';
    _lastNameController.text = member.lastName ?? '';
    _photoUrl = member.photoUrl?.trim() ?? '';
    _pendingPhoto = null;
    _photoPreview = null;
    _phoneController.text = member.phone ?? '';
    _dob = member.dob;
    _pickedBranchId = null;
  }

  List<Branch>? get _branches => ref.read(branchesProvider).valueOrNull;

  /// The branch the profile holds, as an API id. A profile without one
  /// counts as the branch this device is on, so opening the form does not
  /// read as an edit.
  String? _profileBranchId(User member) =>
      branchApiIdOf(_branches, member.branch) ??
      branchApiIdOf(_branches, ref.read(currentBranchProvider).valueOrNull);

  Future<void> _pickBranch(String? shownName) async {
    final choice = await showBranchPicker(context, current: shownName);
    final name = choice?.name;
    if (name == null || !mounted) return;
    final id = branchApiIdFor(_branches, name);
    if (id == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('That branch cannot be saved right now. Try again.'),
        ),
      );
      return;
    }
    setState(() => _pickedBranchId = id);
  }

  /// The fields that differ from [_original], as the API takes them: trimmed
  /// text, `''` for a cleared field, the birthday as `yyyy-MM-dd`.
  Map<String, String> get _changes {
    final original = _original;
    if (original == null) return const {};
    final changes = <String, String>{};
    void diff(String key, String? before, TextEditingController c) {
      final now = c.text.trim();
      if (now != (before ?? '').trim()) changes[key] = now;
    }

    diff('displayName', original.displayName, _nameController);
    diff('firstName', original.firstName, _firstNameController);
    diff('lastName', original.lastName, _lastNameController);
    if (_photoUrl != (original.photoUrl ?? '').trim()) {
      changes['photoUrl'] = _photoUrl;
    }
    diff('phone', original.phone, _phoneController);
    final dob = _dateKey(_dob);
    if (dob != null && dob != _dateKey(original.dob)) changes['dob'] = dob;
    final branchId = _pickedBranchId;
    if (branchId != null && branchId != _profileBranchId(original)) {
      changes['branch'] = branchId;
    }
    return changes;
  }

  bool get _isDirty => _changes.isNotEmpty || _pendingPhoto != null;

  /// What [user] holds for [key], in the form [_changes] uses.
  String _valueOf(User user, String key) =>
      switch (key) {
        'branch' => branchApiIdOf(_branches, user.branch),
        'displayName' => user.displayName,
        'firstName' => user.firstName,
        'lastName' => user.lastName,
        'photoUrl' => user.photoUrl,
        'phone' => user.phone,
        'dob' => _dateKey(user.dob),
        _ => null,
      }?.trim() ??
      '';

  static const _fieldNames = {
    'displayName': 'display name',
    'firstName': 'first name',
    'lastName': 'last name',
    'photoUrl': 'photo',
    'phone': 'phone number',
    'dob': 'birthday',
    'branch': 'branch',
  };

  Future<void> _save() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    if (!_isDirty) return;
    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final k = context.k;
    SnackBar failure(String message) => SnackBar(
      content: Text(message, style: KharisText.body.copyWith(color: k.onError)),
      backgroundColor: k.error,
    );
    // A picked photo goes up first; the profile is only updated once its
    // URL is known.
    final pending = _pendingPhoto;
    if (pending != null) {
      setState(() => _uploading = true);
      try {
        final url = await ref.read(avatarUploaderProvider).upload(pending);
        if (!mounted) return;
        // Kept even if the update below fails, so a retry does not upload
        // the same photo again.
        setState(() {
          _photoUrl = url;
          _pendingPhoto = null;
        });
      } catch (e) {
        final reason = e is AvatarUploadException
            ? e.message
            : 'Please try again.';
        messenger.showSnackBar(failure('Could not upload your photo. $reason'));
        if (mounted) {
          setState(() {
            _uploading = false;
            _saving = false;
          });
        }
        return;
      }
      if (mounted) setState(() => _uploading = false);
    }
    final changes = _changes;
    if (changes.isEmpty) {
      if (mounted) setState(() => _saving = false);
      return;
    }
    try {
      var saved = await ref
          .read(apiAuthRepositoryProvider)
          .updateProfile(
            displayName: changes['displayName'],
            firstName: changes['firstName'],
            lastName: changes['lastName'],
            photoUrl: changes['photoUrl'],
            phone: changes['phone'],
            branch: changes['branch'],
            dob: _dob != null && changes.containsKey('dob') ? _dob : null,
          );
      // The API keeps only the fields it knows; say which did not stick
      // rather than claim the whole form was saved.
      List<String> droppedFrom(User user) => [
        for (final entry in changes.entries)
          if (_valueOf(user, entry.key) != entry.value) _fieldNames[entry.key]!,
      ];
      var dropped = droppedFrom(saved);
      if (dropped.isNotEmpty) {
        // The PATCH answer may leave out fields it did save; check the
        // stored profile before reporting anything as not saved.
        final auth = ref.read(apiAuthRepositoryProvider);
        await auth.refresh();
        saved = auth.currentUser ?? saved;
        dropped = droppedFrom(saved);
      }
      // The member chose this branch, so this device follows it whether or
      // not the API kept it; the profile write is already done.
      final branchName = branchNameFor(_branches, changes['branch']);
      if (branchName != null && mounted) {
        await setActiveBranch(ref, branchName, writeProfile: false);
      }
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            dropped.isEmpty
                ? 'Profile updated'
                : dropped.length == changes.length
                ? 'Your ${_joinAnd(dropped)} could not be saved yet.'
                : 'Profile updated, but your ${_joinAnd(dropped)} could not '
                      'be saved yet.',
          ),
        ),
      );
      if (navigator.canPop()) navigator.pop();
    } on InvalidCredentialsException catch (e) {
      // Surface the real reason: an expired session or a rejected field reads
      // very differently to the member than a network failure.
      messenger.showSnackBar(failure('Could not save: ${e.message}'));
    } on AuthRequestException catch (e) {
      messenger.showSnackBar(failure('Could not save: ${e.message}'));
    } catch (_) {
      messenger.showSnackBar(failure('Could not save. Please try again.'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Offers the library, the camera and (when there is a photo) removing
  /// it; a picked photo is uploaded straight away.
  Future<void> _changePhoto() async {
    if (_uploading || _saving) return;
    final hasPhoto = _photoUrl.isNotEmpty || _photoPreview != null;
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
    if (choice == null || !mounted) return;
    if (choice == _PhotoAction.remove) {
      setState(() {
        _photoUrl = '';
        _pendingPhoto = null;
        _photoPreview = null;
      });
      return;
    }
    await _pickPhoto(
      choice == _PhotoAction.camera ? PhotoSource.camera : PhotoSource.library,
    );
  }

  /// Lets the member pick a photo and shows it; Save uploads it.
  Future<void> _pickPhoto(PhotoSource source) async {
    final messenger = ScaffoldMessenger.of(context);
    final k = context.k;
    void fail(String message) => messenger.showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: KharisText.body.copyWith(color: k.onError),
        ),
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
      return;
    }
    if (bytes == null || !mounted) return;
    if (bytes.length > AvatarUploader.maxBytes) {
      fail('That photo is too large. Choose one under 5 MB.');
      return;
    }
    if (AvatarUploader.imageTypeOf(bytes) == null) {
      fail('Choose a JPEG, PNG, GIF or WebP photo.');
      return;
    }
    setState(() => _pendingPhoto = _photoPreview = bytes);
  }

  Future<void> _pickBirthday() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _dob ?? DateTime(now.year - 25, now.month, now.day),
      firstDate: DateTime(1920),
      lastDate: now,
      helpText: 'Date of birth',
    );
    if (picked != null) setState(() => _dob = picked);
  }

  @override
  Widget build(BuildContext context) {
    final userAsync = ref.watch(currentUserProvider);
    final user = userAsync.valueOrNull;
    // Watched so the form rebuilds once branch ids can be turned into names.
    final branches = ref.watch(branchesProvider).valueOrNull;
    final branch =
        branchNameFor(branches, _pickedBranchId) ??
        ref.watch(currentBranchProvider).valueOrNull;

    // A fresher profile (the refresh in initState, or a branch change)
    // refills the form, unless the member has started editing it.
    ref.listen<AsyncValue<User?>>(currentUserProvider, (_, next) {
      final fresh = next.valueOrNull;
      if (fresh == null || !hasMemberProfile(fresh) || _saving) return;
      if (_original != null && _isDirty) return;
      setState(() => _fill(fresh));
    });

    final Widget body;
    if (userAsync.isLoading && user == null) {
      body = const _FormSkeleton();
    } else if (!hasMemberProfile(user)) {
      body = const _SignInPrompt();
    } else {
      if (_original == null) _fill(user!);
      body = _form(user!, branch);
    }

    return Scaffold(
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: KSize.maxContentWidth),
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(
                top: KSpace.md,
                bottom: KSize.contentBottomPad,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const KScreenHeader(title: 'Edit profile'),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      KSpace.gutter,
                      KSpace.x3,
                      KSpace.gutter,
                      0,
                    ),
                    child: body,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _form(User member, String? branch) {
    final k = context.k;
    final dob = _dob;
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: _AvatarPicker(
              photoUrl: _photoUrl,
              preview: _photoPreview,
              initial: _initialOf(member),
              uploading: _uploading,
              onTap: _changePhoto,
            ),
          ),
          const SizedBox(height: KSpace.x3),
          KTextField(
            key: const ValueKey('profile-display-name'),
            label: 'Display name',
            controller: _nameController,
            hint: 'How you appear in the app',
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.nickname],
            inputFormatters: _nameLimit,
            validator: (v) =>
                (v == null || v.trim().isEmpty) ? 'Enter your name' : null,
          ),
          const SizedBox(height: KSpace.gutter),
          KTextField(
            key: const ValueKey('profile-first-name'),
            label: 'First name (optional)',
            controller: _firstNameController,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.givenName],
            inputFormatters: _nameLimit,
          ),
          const SizedBox(height: KSpace.gutter),
          KTextField(
            key: const ValueKey('profile-last-name'),
            label: 'Last name (optional)',
            controller: _lastNameController,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.familyName],
            inputFormatters: _nameLimit,
          ),
          const SizedBox(height: KSpace.gutter),
          KFieldLabel(
            label: 'Home branch',
            child: KListGroup(
              children: [
                KListRow(
                  key: const ValueKey('profile-campus-row'),
                  title: branch == null
                      ? kChooseBranchLabel
                      : kharisBranchName(branch),
                  trailing: Text(
                    'Change',
                    style: KharisText.link.copyWith(color: k.primaryText),
                  ),
                  onTap: () => _pickBranch(branch),
                ),
              ],
            ),
          ),
          const SizedBox(height: KSpace.gutter),
          KTextField(
            key: const ValueKey('profile-phone'),
            label: 'Phone (optional)',
            controller: _phoneController,
            hint: '+44 ...',
            keyboardType: TextInputType.phone,
            textInputAction: TextInputAction.done,
            autofillHints: const [AutofillHints.telephoneNumber],
            validator: _validatePhone,
          ),
          const SizedBox(height: KSpace.gutter),
          KFieldLabel(
            label: 'Birthday (optional)',
            child: KListGroup(
              children: [
                KListRow(
                  key: const ValueKey('profile-birthday-row'),
                  title: dob == null
                      ? 'Add your birthday'
                      : DateFormat('d MMMM y').format(dob),
                  showChevron: true,
                  onTap: _pickBirthday,
                ),
              ],
            ),
          ),
          const SizedBox(height: KSpace.section),
          KButton(
            key: const ValueKey('profile-save'),
            label: 'Save changes',
            expand: true,
            loading: _saving,
            onPressed: _isDirty ? _save : null,
          ),
          const SizedBox(height: KSpace.section),
          // Moved here from More, which keeps to the design's five rows.
          // Deleting an account must stay reachable in the app.
          KListGroup(
            children: [
              KListRow(
                key: const Key('profile-row-privacy'),
                leading: const KIcon(KIcons.lock),
                title: 'Privacy policy',
                onTap: () => unawaited(
                  launchUrl(
                    Uri.parse(kPrivacyPolicyUrl),
                    mode: LaunchMode.inAppBrowserView,
                  ),
                ),
              ),
              KListRow(
                key: const Key('more-row-delete-account'),
                leading: const KIcon(KIcons.close),
                title: 'Delete account',
                onTap: () => unawaited(confirmDeleteAccount(context, member)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

enum _PhotoAction { library, camera, remove }

/// The letter shown when there is no photo: the display name's first, or
/// the email's.
String _initialOf(User member) {
  final source = member.displayName.trim().isNotEmpty
      ? member.displayName.trim()
      : member.email.trim();
  return source.isEmpty ? '?' : source.characters.first;
}

/// The member's photo in a circle with a camera badge; tap to change it.
/// Shows the picked photo at once and a spinner over it while it uploads.
class _AvatarPicker extends StatelessWidget {
  const _AvatarPicker({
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

/// Field-sized blocks while the member's profile loads.
class _FormSkeleton extends StatelessWidget {
  const _FormSkeleton();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var i = 0; i < 5; i++) ...[
          if (i > 0) const SizedBox(height: KSpace.gutter),
          const KSkeleton(height: KSize.listRow),
        ],
      ],
    );
  }
}

/// Shown to guests and signed-out sessions: there is no member profile to
/// edit, so offer the way to get one.
class _SignInPrompt extends StatelessWidget {
  const _SignInPrompt();

  @override
  Widget build(BuildContext context) {
    return KEmptyState(
      icon: KIcons.users,
      title: 'Sign in to edit your profile',
      hint: 'Your name, photo and details are saved to your Kharis account.',
      action: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KButton(
            label: 'Sign in',
            expand: true,
            onPressed: () => context.push('/login'),
          ),
          const SizedBox(height: KSpace.md),
          KButton(
            label: 'Create an account',
            variant: KButtonVariant.text,
            expand: true,
            onPressed: () => context.push('/register'),
          ),
        ],
      ),
    );
  }
}
