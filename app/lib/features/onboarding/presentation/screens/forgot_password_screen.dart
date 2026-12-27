import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:kharis_app/features/onboarding/data/auth_repository.dart';
import 'package:kharis_app/features/onboarding/presentation/screens/register_screen.dart'
    show validateNewPassword, kMinPasswordLength;
import 'package:kharis_app/shared/providers/auth_provider.dart';
import 'package:kharis_app/shared/widgets/resend_code_button.dart';
import 'package:kharis_app/ui/components/components.dart';

/// What [ForgotPasswordScreen] tells the member once a code is asked for.
/// The API answers the same whether or not the email has an account, so the
/// app must not claim more.
const String kResetCodeSentMessage =
    "If this email has an account, we've sent a code.";

/// Shown on sign-in after a successful reset.
const String kPasswordResetDoneMessage =
    'Your password has been changed. Sign in with your new password; '
    'you have been signed out on all your devices.';

/// Forgot password, in two steps on one screen:
/// 1. the email (`POST auth/forgot-password`), then
/// 2. the 8-digit code from the email, kept as text because it can start
///    with 0, and the new password (`POST auth/reset-password`).
///
/// "Resend code" asks again, at most once a minute (sooner reports success
/// but sends nothing). After a reset the member goes to sign-in: the API
/// signs out every device.
class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key, this.initialEmail = ''});

  final String initialEmail;

  @override
  ConsumerState<ForgotPasswordScreen> createState() =>
      _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  final _emailForm = GlobalKey<FormState>();
  final _resetForm = GlobalKey<FormState>();
  late final _email = TextEditingController(text: widget.initialEmail);
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();

  /// The email a code was asked for; null while on the email step.
  String? _sentTo;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  static String _messageOf(Object e) => switch (e) {
    InvalidCredentialsException(:final message) => message,
    AuthRequestException(:final message) => message,
    _ => 'Something went wrong. Please try again.',
  };

  Future<void> _sendCode() async {
    if (_busy || !_emailForm.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    final email = _email.text.trim();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(authRepositoryProvider).sendPasswordResetEmail(email);
      if (mounted) setState(() => _sentTo = email);
    } catch (e) {
      if (mounted) setState(() => _error = _messageOf(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _resend() async {
    final email = _sentTo;
    if (email == null) return false;
    setState(() => _error = null);
    try {
      await ref.read(authRepositoryProvider).sendPasswordResetEmail(email);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text(kResetCodeSentMessage)));
      }
      return true;
    } catch (e) {
      if (mounted) setState(() => _error = _messageOf(e));
      return false;
    }
  }

  Future<void> _reset() async {
    final email = _sentTo;
    if (email == null || _busy || !_resetForm.currentState!.validate()) {
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(apiAuthRepositoryProvider)
          .resetPassword(
            email: email,
            code: _code.text,
            // Trimmed, as sign-in trims it.
            password: _password.text.trim(),
          );
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      context.go('/login');
      messenger.showSnackBar(
        const SnackBar(content: Text(kPasswordResetDoneMessage)),
      );
    } catch (e) {
      if (mounted) setState(() => _error = _messageOf(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sentTo = _sentTo;
    return Scaffold(
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: KSize.maxContentWidth),
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(vertical: KSpace.gutter),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const KScreenHeader(title: 'Reset your password'),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: KSpace.gutter,
                    ),
                    child: sentTo == null
                        ? _emailStep(context)
                        : _resetStep(context, sentTo),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _errorBlock() => _error == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(bottom: KSpace.xl),
          child: KInlineError(_error!),
        );

  Widget _emailStep(BuildContext context) {
    return Form(
      key: _emailForm,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: KSpace.md),
          Text(
            "Enter your account's email and we'll send you a code to set a "
            'new password.',
            style: KharisText.body.copyWith(color: context.k.muted),
          ),
          const SizedBox(height: KSpace.section),
          KTextField(
            key: const ValueKey('forgot-email'),
            label: 'Email address',
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.send,
            autofillHints: const [AutofillHints.email],
            onFieldSubmitted: (_) => _sendCode(),
            validator: (v) {
              final value = v?.trim() ?? '';
              if (value.isEmpty) return 'Email is required';
              if (!RegExp(r'^[^@]+@[^@]+\.[^@]+').hasMatch(value)) {
                return 'Enter a valid email address';
              }
              return null;
            },
          ),
          const SizedBox(height: KSpace.section),
          _errorBlock(),
          KButton(
            key: const ValueKey('forgot-send'),
            label: 'Send code',
            size: KButtonSize.cta,
            expand: true,
            loading: _busy,
            onPressed: _sendCode,
          ),
        ],
      ),
    );
  }

  Widget _resetStep(BuildContext context, String sentTo) {
    final k = context.k;
    return Form(
      key: _resetForm,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: KSpace.md),
          Text(
            kResetCodeSentMessage,
            key: const ValueKey('forgot-sent'),
            style: KharisText.itemTitle.copyWith(color: k.text),
          ),
          const SizedBox(height: KSpace.xs),
          Text(
            'Check $sentTo, including spam. The code works for 15 minutes.',
            style: KharisText.body.copyWith(color: k.muted),
          ),
          const SizedBox(height: KSpace.section),
          KTextField(
            key: const ValueKey('reset-code'),
            label: 'Code',
            controller: _code,
            hint: '8 digits',
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.oneTimeCode],
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(8),
            ],
            validator: (v) => (v ?? '').length == 8
                ? null
                : 'Enter the 8-digit code from the email',
          ),
          const SizedBox(height: KSpace.x3),
          KTextField(
            key: const ValueKey('reset-password'),
            label: 'New password',
            hint: 'At least $kMinPasswordLength characters',
            controller: _password,
            password: true,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.newPassword],
            validator: validateNewPassword,
          ),
          const SizedBox(height: KSpace.x3),
          KTextField(
            key: const ValueKey('reset-confirm'),
            label: 'Confirm new password',
            controller: _confirm,
            password: true,
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => _reset(),
            validator: (v) =>
                v == _password.text ? null : 'Passwords do not match',
          ),
          const SizedBox(height: KSpace.section),
          _errorBlock(),
          KButton(
            key: const ValueKey('reset-submit'),
            label: 'Set new password',
            size: KButtonSize.cta,
            expand: true,
            loading: _busy,
            onPressed: _reset,
          ),
          const SizedBox(height: KSpace.x3),
          Center(
            child: ResendCodeButton(
              onResend: _resend,
              coolingDownAtStart: true,
            ),
          ),
          const SizedBox(height: KSpace.md),
          Center(
            child: KTextLink(
              key: const ValueKey('forgot-change-email'),
              label: 'Use a different email',
              onTap: _busy
                  ? null
                  : () => setState(() {
                      _sentTo = null;
                      _error = null;
                      _code.clear();
                    }),
            ),
          ),
        ],
      ),
    );
  }
}
