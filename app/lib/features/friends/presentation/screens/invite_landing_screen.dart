import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:kharis_app/core/constants/app_links.dart';
import 'package:kharis_app/features/shared_links/presentation/open_in_app_banner.dart';
import 'package:kharis_app/ui/components/components.dart';

/// A friend's invite link opened in a browser (`/f/<code>` on the web): the
/// app is not installed, or the link did not open it. Get the app from the
/// store that fits the phone, then open the link again (or tap "Open in the
/// Kharis app") to add the friend.
class InviteLandingScreen extends StatelessWidget {
  InviteLandingScreen({
    super.key,
    required this.code,
    TargetPlatform? platform,
    Uri? landed,
  }) : platform = platform ?? defaultTargetPlatform,
       landed = landed ?? Uri.base;

  final String code;
  final TargetPlatform platform;

  /// The address the browser opened.
  final Uri landed;

  void _open(Uri uri) => unawaited(
    launchUrl(uri, webOnlyWindowName: '_self').catchError((Object _) => false),
  );

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final ios = platform == TargetPlatform.iOS;
    final android = platform == TargetPlatform.android;
    final appStore = AppLinks.appStoreUrl;

    final store = <Widget>[
      if (!android)
        appStore == null
            ? Text(
                'On iPhone: search for "Kharis Church" in the App Store.',
                key: const Key('invite-landing-app-store-search'),
                textAlign: TextAlign.center,
                style: KharisText.body.copyWith(color: k.muted),
              )
            : KButton(
                key: const Key('invite-landing-app-store'),
                label: 'Get it on the App Store',
                size: KButtonSize.cta,
                expand: true,
                onPressed: () => _open(Uri.parse(appStore)),
              ),
      if (!ios)
        KButton(
          key: const Key('invite-landing-play'),
          label: 'Get it on Google Play',
          size: KButtonSize.cta,
          variant: android ? KButtonVariant.primary : KButtonVariant.outline,
          expand: true,
          onPressed: () => _open(Uri.parse(AppLinks.playStoreUrl)),
        ),
    ];

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(KSpace.gutter),
              children: [
                const Center(child: KDoveMark(size: KSize.artwork)),
                const SizedBox(height: KSpace.x3),
                Text(
                  'You’re invited to Kharis',
                  key: const Key('invite-landing-title'),
                  textAlign: TextAlign.center,
                  style: KharisText.pageTitle.copyWith(color: k.text),
                ),
                const SizedBox(height: KSpace.md),
                Text(
                  'A friend wants to read the Bible with you. Get the Kharis '
                  'app, create an account or log in, then open this link again '
                  'to add them.',
                  textAlign: TextAlign.center,
                  style: KharisText.body.copyWith(color: k.muted),
                ),
                const SizedBox(height: KSpace.section),
                for (final (i, button) in store.indexed) ...[
                  if (i > 0) const SizedBox(height: KSpace.md),
                  button,
                ],
                const SizedBox(height: KSpace.x3),
                Center(
                  child: KTextLink(
                    key: const Key('invite-landing-open'),
                    label: 'I have the app: open in Kharis',
                    onTap: () => _open(openInAppUri(landed, platform)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
