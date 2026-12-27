import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:kharis_app/ui/components/components.dart';

/// Reminds a member whose email is not verified yet (`isEmailVerified`
/// false) and opens the code screen. Shown on More and Edit profile; sign-up
/// lets them skip verifying, so this is how they come back to it.
class VerifyEmailReminder extends StatelessWidget {
  const VerifyEmailReminder({super.key});

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return KCard(
      key: const Key('verify-email-reminder'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const KIconTile(KIcons.bell),
              const SizedBox(width: KSpace.xl),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Verify your email',
                      style: KharisText.title.copyWith(color: k.text),
                    ),
                    const SizedBox(height: KSpace.xs),
                    Text(
                      'Enter the code we emailed you, so you can always get '
                      'back into your account.',
                      style: KharisText.meta.copyWith(color: k.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: KSpace.x3),
          KButton(
            key: const Key('verify-email-open'),
            label: 'Enter code',
            variant: KButtonVariant.tonal,
            expand: true,
            onPressed: () => context.push('/verify-email'),
          ),
        ],
      ),
    );
  }
}
