import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:kharis_app/features/onboarding/data/auth_repository.dart';
import 'package:kharis_app/features/onboarding/data/onboarding_provider.dart';
import 'package:kharis_app/shared/models/model.dart/create_user.dart';
import 'package:kharis_app/shared/providers/auth_provider.dart';
import 'package:kharis_app/shared/widgets/dialog.dart';
import 'package:kharis_app/shared/widgets/notification_message.dart';
import 'package:kharis_app/ui/components/components.dart';

class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key});

  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();

  String? _errorMessage;
  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  // ── Actions ────────────────────────────────────────────────────────────────

  Future<void> _createAccount() async {
    if (!_formKey.currentState!.validate()) return;
    ref
        .read(onboardingProvider.notifier)
        .createUser(
          user: CreateUserModel(
            email: _emailController.text.trim(),
            password: _passwordController.text.trim(),
            displayName: _nameController.text.trim(),
            role: "user",
          ),
        );
  }

  // ── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    ref.listen(onboardingProvider, (previous, next) {
      // Loading
      if (next.isLoading) {
        DialogUtil.showLoadingDialog(context);
      }
      // Error
      else if (next.hasError) {
        DialogUtil.dismissLoadingDialog(context);
        NotificationMessage.showError(context, message: next.error.toString());
      }
      // Success
      else if (previous?.isLoading == true && next.hasValue) {
        DialogUtil.dismissLoadingDialog(context);
        context.go('/home');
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
                          const SizedBox(height: KSpace.section),
                          KTextField(
                            label: 'Display name',
                            controller: _nameController,
                            textInputAction: TextInputAction.next,
                            textCapitalization: TextCapitalization.words,
                            validator: (v) {
                              if (v == null || v.trim().isEmpty) {
                                return 'Name is required';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: KSpace.x3),
                          KTextField(
                            label: 'Email address',
                            controller: _emailController,
                            keyboardType: TextInputType.emailAddress,
                            textInputAction: TextInputAction.next,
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
                            label: 'Password',
                            controller: _passwordController,
                            password: true,
                            textInputAction: TextInputAction.next,
                            validator: (v) {
                              if (v == null || v.isEmpty) {
                                return 'Password is required';
                              }
                              if (v.length < 6) {
                                return 'Password must be at least 6 characters';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: KSpace.x3),
                          KTextField(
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
