import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:kharis_app/features/onboarding/data/auth_repository.dart';
import 'package:kharis_app/shared/models/user.dart';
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

/// Lets a signed-in member edit their display name, first and last name,
/// avatar, phone and birthday, saved to their Kharis account
/// (`PATCH users/me`). The branch row opens the shared branch sheet, which
/// persists through [setActiveBranch] like every other branch change. Guests
/// see a sign-in prompt instead of a form that cannot save.
class EditProfileScreen extends ConsumerStatefulWidget {
  const EditProfileScreen({super.key});

  @override
  ConsumerState<EditProfileScreen> createState() => _EditProfileScreenState();
}

/// Caps names without the visible counter `maxLength` would add.
final _nameLimit = [LengthLimitingTextInputFormatter(60)];

final _phonePattern = RegExp(r'^\+?[0-9 ()\-]{7,20}$');

/// Null for an empty or valid http(s) URL, otherwise what is wrong.
String? _validatePhotoUrl(String? raw) {
  final value = raw?.trim() ?? '';
  if (value.isEmpty) return null;
  final uri = Uri.tryParse(value);
  final ok =
      uri != null &&
      (uri.scheme == 'https' || uri.scheme == 'http') &&
      uri.host.isNotEmpty;
  return ok ? null : 'Enter a web address starting with https://';
}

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
  final _photoController = TextEditingController();
  final _phoneController = TextEditingController();
  DateTime? _dob;
  bool _saving = false;

  /// The profile the form was filled from; edits are measured against it.
  User? _original;

  List<TextEditingController> get _controllers => [
    _nameController,
    _firstNameController,
    _lastNameController,
    _photoController,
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
    _photoController.text = member.photoUrl ?? '';
    _phoneController.text = member.phone ?? '';
    _dob = member.dob;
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
    diff('photoUrl', original.photoUrl, _photoController);
    diff('phone', original.phone, _phoneController);
    final dob = _dateKey(_dob);
    if (dob != null && dob != _dateKey(original.dob)) changes['dob'] = dob;
    return changes;
  }

  bool get _isDirty => _changes.isNotEmpty;

  /// What [user] holds for [key], in the form [_changes] uses.
  static String _valueOf(User user, String key) =>
      switch (key) {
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
    'photoUrl': 'avatar',
    'phone': 'phone number',
    'dob': 'birthday',
  };

  Future<void> _save() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    final changes = _changes;
    if (changes.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final k = context.k;
    SnackBar failure(String message) => SnackBar(
      content: Text(message, style: KharisText.body.copyWith(color: k.onError)),
      backgroundColor: k.error,
    );
    try {
      final saved = await ref
          .read(apiAuthRepositoryProvider)
          .updateProfile(
            displayName: changes['displayName'],
            firstName: changes['firstName'],
            lastName: changes['lastName'],
            photoUrl: changes['photoUrl'],
            phone: changes['phone'],
            dob: _dob != null && changes.containsKey('dob') ? _dob : null,
          );
      // The API keeps only the fields it knows; say which did not stick
      // rather than claim the whole form was saved.
      final dropped = [
        for (final entry in changes.entries)
          if (_valueOf(saved, entry.key) != entry.value)
            _fieldNames[entry.key]!,
      ];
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
      if (router.canPop()) router.pop();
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
    final branch = ref.watch(currentBranchProvider).valueOrNull;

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
                  onTap: () => pickActiveBranch(context, ref),
                ),
              ],
            ),
          ),
          const SizedBox(height: KSpace.gutter),
          KTextField(
            key: const ValueKey('profile-photo-url'),
            label: 'Avatar image URL (optional)',
            controller: _photoController,
            hint: 'https://...',
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.next,
            validator: _validatePhotoUrl,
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
