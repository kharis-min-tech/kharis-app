import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:kharis_app/features/onboarding/data/onboarding_provider.dart';
import 'package:kharis_app/features/settings/data/avatar_upload.dart';
import 'package:kharis_app/features/settings/presentation/widgets/profile_photo_picker.dart';
import 'package:kharis_app/shared/models/model.dart/create_user.dart';
import 'package:kharis_app/shared/providers/branch_provider.dart';
import 'package:kharis_app/shared/providers/onboarding_provider.dart';
import 'package:kharis_app/shared/widgets/dialog.dart';
import 'package:kharis_app/shared/widgets/notification_message.dart';
import 'package:kharis_app/ui/components/components.dart';

/// The shortest password the API accepts.
const int kMinPasswordLength = 8;

/// Null for a password the API accepts, otherwise what is wrong.
String? validateNewPassword(String? value) {
  if (value == null || value.isEmpty) return 'Password is required';
  if (value.length < kMinPasswordLength) {
    return 'Password must be at least $kMinPasswordLength characters';
  }
  return null;
}

/// Sign-up: an optional photo, display name, optional first and last name,
/// email and password (`POST auth/register`, never a role). Once the account
/// exists the app is signed in with its token, so the branch picked during
/// onboarding is saved to the profile and the photo is uploaded and saved
/// (`POST users/me/profile-image`, then `PATCH users/me {imageUrl}`); then
/// the member confirms their email ([VerifyEmailScreen]).
class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key});

  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _firstNameController = TextEditingController();
  final _lastNameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();

  /// The photo picked on this form, uploaded once the account exists.
  Uint8List? _photo;

  String? _errorMessage;

  /// True while this screen's own sign-up runs, so a sign-in elsewhere on
  /// the shared [onboardingProvider] never drives this screen.
  bool _creating = false;

  @override
  void dispose() {
    _nameController.dispose();
    _firstNameController.dispose();
    _lastNameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  // ── Actions ────────────────────────────────────────────────────────────────

  Future<void> _pickPhoto() async {
    final pick = await chooseProfilePhoto(
      context,
      ref,
      hasPhoto: _photo != null,
    );
    if (pick == null || !mounted) return;
    setState(() {
      _photo = switch (pick) {
        PhotoPicked(:final bytes) => bytes,
        PhotoRemoved() => null,
      };
    });
  }

  Future<void> _createAccount() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _errorMessage = null);
    _creating = true;
    ref
        .read(onboardingProvider.notifier)
        .createUser(
          user: CreateUserModel(
            email: _emailController.text.trim(),
            // Trimmed, as sign-in trims it, so both always agree.
            password: _passwordController.text.trim(),
            displayName: _nameController.text.trim(),
            firstName: _firstNameController.text.trim(),
            lastName: _lastNameController.text.trim(),
          ),
        );
  }

  /// Runs once the account exists and the app holds its token. Each step is
  /// best effort: the account is made, so nothing here may undo it.
  Future<void> _afterSignUp() async {
    final messenger = ScaffoldMessenger.of(context);

    // The branch picked during onboarding, now saved as the profile's
    // branchId (skipped branch: nothing to save).
    final branch = ref.read(onboardingRepositoryProvider).selectedBranch;
    if (branch != null && branch.isNotEmpty) {
      await setActiveBranch(ref, branch);
    }

    final photo = _photo;
    if (photo != null) {
      try {
        await ref.read(profilePhotoSaverProvider).save(photo);
      } catch (e) {
        final reason = e is AvatarUploadException ? ' ${e.message}' : '';
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              'Your account is ready, but your photo was not saved.$reason '
              'You can add it from Edit profile.',
            ),
          ),
        );
      }
    }
    if (!mounted) return;
    DialogUtil.dismissLoadingDialog(context);
    context.go('/verify-email?sent=1');
  }

  // ── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    ref.listen(onboardingProvider, (previous, next) {
      if (!_creating) return;
      if (!next.isLoading) _creating = false;
      // Loading
      if (next.isLoading) {
        DialogUtil.showLoadingDialog(context);
      }
      // Error: wrong details, or the email already has an account. Shown,
      // never a sign-out.
      else if (next.hasError) {
        DialogUtil.dismissLoadingDialog(context);
        NotificationMessage.showError(context, message: next.error.toString());
      }
      // Success: the loading dialog stays up while the photo uploads.
      else if (previous?.isLoading == true && next.hasValue) {
        unawaited(_afterSignUp());
      }
    });
    return Scaffold(
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: KSize.maxContentWidth),
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(vertical: KSpace.gutter),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const KScreenHeader(title: 'Create account'),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: KSpace.gutter,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const SizedBox(height: KSpace.md),
                          Text(
                            'Join the Kharis family',
                            style: KharisText.body.copyWith(color: k.muted),
                          ),
                          const SizedBox(height: KSpace.x3),
                          Center(
                            child: ProfileAvatarPicker(
                              photoUrl: '',
                              preview: _photo,
                              initial: profileInitialOf(
                                _nameController.text,
                                _emailController.text,
                              ),
                              uploading: false,
                              onTap: _pickPhoto,
                            ),
                          ),
                          const SizedBox(height: KSpace.md),
                          Center(
                            child: Text(
                              'Add a photo (optional)',
                              style: KharisText.meta.copyWith(color: k.muted),
                            ),
                          ),
                          const SizedBox(height: KSpace.section),
                          KTextField(
                            key: const ValueKey('register-display-name'),
                            label: 'Display name',
                            controller: _nameController,
                            textInputAction: TextInputAction.next,
                            textCapitalization: TextCapitalization.words,
                            onChanged: (_) => setState(() {}),
                            validator: (v) {
                              if (v == null || v.trim().isEmpty) {
                                return 'Name is required';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: KSpace.x3),
                          KTextField(
                            key: const ValueKey('register-first-name'),
                            label: 'First name (optional)',
                            controller: _firstNameController,
                            textInputAction: TextInputAction.next,
                            textCapitalization: TextCapitalization.words,
                            autofillHints: const [AutofillHints.givenName],
                          ),
                          const SizedBox(height: KSpace.x3),
                          KTextField(
                            key: const ValueKey('register-last-name'),
                            label: 'Last name (optional)',
                            controller: _lastNameController,
                            textInputAction: TextInputAction.next,
                            textCapitalization: TextCapitalization.words,
                            autofillHints: const [AutofillHints.familyName],
                          ),
                          const SizedBox(height: KSpace.x3),
                          KTextField(
                            key: const ValueKey('register-email'),
                            label: 'Email address',
                            controller: _emailController,
                            keyboardType: TextInputType.emailAddress,
                            textInputAction: TextInputAction.next,
                            autofillHints: const [AutofillHints.email],
                            validator: (v) {
                              if (v == null || v.trim().isEmpty) {
                                return 'Email is required';
                              }
                              if (!RegExp(
                                r'^[^@]+@[^@]+\.[^@]+',
                              ).hasMatch(v.trim())) {
                                return 'Enter a valid email address';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: KSpace.x3),
                          KTextField(
                            key: const ValueKey('register-password'),
                            label: 'Password',
                            hint: 'At least $kMinPasswordLength characters',
                            controller: _passwordController,
                            password: true,
                            textInputAction: TextInputAction.next,
                            autofillHints: const [AutofillHints.newPassword],
                            validator: validateNewPassword,
                          ),
                          const SizedBox(height: KSpace.x3),
                          KTextField(
                            key: const ValueKey('register-confirm'),
                            label: 'Confirm password',
                            controller: _confirmController,
                            password: true,
                            textInputAction: TextInputAction.done,
                            onFieldSubmitted: (_) => _createAccount(),
                            validator: (v) {
                              if (v == null || v.isEmpty) {
                                return 'Please confirm your password';
                              }
                              if (v != _passwordController.text) {
                                return 'Passwords do not match';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: KSpace.section),
                          if (_errorMessage != null) ...[
                            KInlineError(_errorMessage!),
                            const SizedBox(height: KSpace.xl),
                          ],
                          KButton(
                            key: const ValueKey('register-submit'),
                            label: 'Create account',
                            size: KButtonSize.cta,
                            expand: true,
                            onPressed: _createAccount,
                          ),
                          const SizedBox(height: KSpace.x3),
                          Wrap(
                            alignment: WrapAlignment.center,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: KSpace.md,
                            children: [
                              Text(
                                'Already have an account?',
                                style: KharisText.body.copyWith(color: k.muted),
                              ),
                              KTextLink(
                                label: 'Sign in',
                                onTap: () => context.pop(),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
