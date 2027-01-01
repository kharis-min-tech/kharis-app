import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:kharis_app/features/onboarding/data/onboarding_provider.dart';
import 'package:kharis_app/shared/providers/auth_provider.dart';
import 'package:kharis_app/shared/widgets/dialog.dart';
import 'package:kharis_app/shared/widgets/notification_message.dart';
import 'package:kharis_app/ui/components/components.dart';

final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  bool _isLoading = false;
  String? _errorMessage;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  // ── Actions ────────────────────────────────────────────────────────────────

  /// True while this screen's own sign-in runs. Register, pushed above,
  /// shares [onboardingProvider]: its sign-up must not drive this screen.
  bool _signingIn = false;

  Future<void> _signIn() async {
    if (!_formKey.currentState!.validate()) return;
    _signingIn = true;
    ref
        .read(onboardingProvider.notifier)
        .login(
          email: _emailController.text.trim(),
          password: _passwordController.text.trim(),
        );
  }

  Future<void> _continueAsGuest() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      await ref.read(authRepositoryProvider).loginAsGuest();
      // Guests skip register's branch step, so ask here; otherwise the
      // events feed defaults to every branch at once (tester feedback).
      if (mounted) context.go('/branch-selection');
    } catch (_) {
      // A silent failure reads as a dead button (tester feedback), so say so.
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage =
              'Could not continue as a guest. Check your connection and '
              'try again.';
        });
      }
    }
  }

  /// Opens the code-based reset (an emailed 8-digit code, then a new
  /// password), carrying over any email already typed.
  void _forgotPassword() {
    final email = _emailController.text.trim();
    context.push(
      email.isEmpty
          ? '/forgot-password'
          : '/forgot-password?email=${Uri.encodeQueryComponent(email)}',
    );
  }

  // ── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    ref.listen(onboardingProvider, (previous, next) {
      if (!_signingIn) return;
      if (!next.isLoading) _signingIn = false;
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
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: KSpace.gutter),
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: KDoveMark(size: KSize.thumb),
                      ),
                    ),
                    const SizedBox(height: KSpace.x3),
                    const KScreenHeader(title: 'Welcome back'),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: KSpace.gutter,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const SizedBox(height: KSpace.md),
                          Text(
                            'Sign in to your account',
                            style: KharisText.body.copyWith(color: k.muted),
                          ),
                          const SizedBox(height: KSpace.section),
                          KTextField(
                            label: 'Email address',
                            controller: _emailController,
                            keyboardType: TextInputType.emailAddress,
                            autofillHints: const [AutofillHints.email],
                            textInputAction: TextInputAction.next,
                            validator: (v) {
                              if (v == null || v.trim().isEmpty) {
                                return 'Email is required';
                              }
                              if (!_emailPattern.hasMatch(v.trim())) {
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
                            autofillHints: const [AutofillHints.password],
                            textInputAction: TextInputAction.done,
                            onFieldSubmitted: (_) => _signIn(),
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
                          Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: KTextLink(
                              label: 'Forgot password?',
                              onTap: _isLoading ? null : _forgotPassword,
                            ),
                          ),
                          const SizedBox(height: KSpace.md),
                          if (_errorMessage != null) ...[
                            KInlineError(_errorMessage!),
                            const SizedBox(height: KSpace.xl),
                          ],
                          KButton(
                            label: 'Sign in',
                            size: KButtonSize.cta,
                            expand: true,
                            loading: _isLoading,
                            onPressed: _signIn,
                          ),
                          const SizedBox(height: KSpace.xl),
                          KButton(
                            label: 'Continue as guest',
                            variant: KButtonVariant.outline,
                            expand: true,
                            onPressed: _isLoading ? null : _continueAsGuest,
                          ),
                          const SizedBox(height: KSpace.x3),
                          Wrap(
                            alignment: WrapAlignment.center,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: KSpace.md,
                            children: [
                              Text(
                                "Don't have an account?",
                                style: KharisText.body.copyWith(color: k.muted),
                              ),
                              KTextLink(
                                label: 'Register',
                                onTap: () => context.push('/register'),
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
