import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:kharis_app/features/friends/providers/friends_providers.dart';
import 'package:kharis_app/features/onboarding/data/auth_repository.dart';
import 'package:kharis_app/shared/providers/auth_provider.dart';
import 'package:kharis_app/shared/widgets/resend_code_button.dart';
import 'package:kharis_app/ui/components/components.dart';

/// Confirms the member's email with the 6-digit code the API sends at
/// sign-up (`POST auth/verify-email`). Codes last 15 minutes and allow 5
/// wrong tries; "Resend code" (`POST auth/resend-verification`) waits a
/// minute between sends.
///
/// "Skip for now" always leaves: emails are not live yet, so nobody may be
/// stuck here. The More profile card and Edit profile remind them later.
class VerifyEmailScreen extends ConsumerStatefulWidget {
  const VerifyEmailScreen({super.key, this.codeJustSent = false});

  /// True straight after sign-up, when the API has just sent a code.
  final bool codeJustSent;

  @override
  ConsumerState<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

class _VerifyEmailScreenState extends ConsumerState<VerifyEmailScreen> {
  final _code = TextEditingController();
  bool _verifying = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  bool get _complete => _code.text.length == 6;

  /// Back where the member came from: the screen underneath when pushed from
  /// a reminder, otherwise into the app.
  void _leave() {
    if (context.canPop()) {
      context.pop();
    } else {
      // A new account: "Finding friends" once, then Home.
      context.go(ref.read(setupNextPathProvider));
    }
  }

  void _say(String message) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(message)));

  Future<void> _verify() async {
    if (!_complete || _verifying) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _verifying = true;
      _error = null;
    });
    try {
      await ref.read(apiAuthRepositoryProvider).verifyEmail(_code.text);
      if (!mounted) return;
      _say('Your email is verified.');
      _leave();
    } catch (e) {
      if (mounted) setState(() => _error = _messageOf(e));
    } finally {
      if (mounted) setState(() => _verifying = false);
    }
  }

  /// Sends a new code. True when the cooldown should start.
  Future<bool> _resend() async {
    setState(() => _error = null);
    try {
      await ref.read(apiAuthRepositoryProvider).resendVerification();
      if (mounted) {
        _say('We sent a new code. The previous one no longer works.');
      }
      return true;
    } on EmailAlreadyVerifiedException catch (e) {
      if (mounted) {
        _say(e.message);
        _leave();
      }
      return false;
    } catch (e) {
      if (mounted) setState(() => _error = _messageOf(e));
      // Too soon counts as sent: asking again would not help.
      return e is AuthRequestException &&
          e.message.startsWith('Too many attempts');
    }
  }

  static String _messageOf(Object e) => switch (e) {
    InvalidCredentialsException(:final message) => message,
    AuthRequestException(:final message) => message,
    EmailAlreadyInUseException(:final message) => message,
    _ => 'Something went wrong. Please try again.',
  };

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final email = ref.watch(currentUserProvider).valueOrNull?.email ?? '';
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
                  const KScreenHeader(title: 'Verify your email'),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: KSpace.gutter,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SizedBox(height: KSpace.md),
                        Text(
                          email.isEmpty
                              ? 'Enter the 6-digit code we emailed you. It '
                                    'works for 15 minutes.'
                              : 'Enter the 6-digit code we sent to $email. '
                                    'It works for 15 minutes.',
                          style: KharisText.body.copyWith(color: k.muted),
                        ),
                        const SizedBox(height: KSpace.section),
                        KTextField(
                          key: const ValueKey('verify-code'),
                          label: 'Verification code',
                          controller: _code,
                          hint: '6 digits',
                          keyboardType: TextInputType.number,
                          textInputAction: TextInputAction.done,
                          autofillHints: const [AutofillHints.oneTimeCode],
                          autofocus: true,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(6),
                          ],
                          onChanged: (_) => setState(() => _error = null),
                          onFieldSubmitted: (_) => _verify(),
                        ),
                        const SizedBox(height: KSpace.xl),
                        if (_error != null) ...[
                          KInlineError(_error!),
                          const SizedBox(height: KSpace.xl),
                        ],
                        KButton(
                          key: const ValueKey('verify-submit'),
                          label: 'Verify email',
                          size: KButtonSize.cta,
                          expand: true,
                          loading: _verifying,
                          onPressed: _complete ? _verify : null,
                        ),
                        const SizedBox(height: KSpace.x3),
                        Center(
                          child: ResendCodeButton(
                            onResend: _resend,
                            coolingDownAtStart: widget.codeJustSent,
                          ),
                        ),
                        const SizedBox(height: KSpace.x3),
                        KButton(
                          key: const ValueKey('verify-skip'),
                          label: 'Skip for now',
                          variant: KButtonVariant.text,
                          expand: true,
                          onPressed: _leave,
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
    );
  }
}
