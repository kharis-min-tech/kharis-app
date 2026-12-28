import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import 'package:kharis_app/core/constants/app_links.dart';
import 'package:kharis_app/features/bible/presentation/bible_routes.dart';
import 'package:kharis_app/features/home/data/bible_repository.dart';
import 'package:kharis_app/features/plans/data/reading_plans.dart';
import 'package:kharis_app/features/plans/presentation/plan_routes.dart';

import '../data/friend_models.dart';
import 'screens/invite_landing_screen.dart';

/// Friends, pushed from More.
const String kFriendsPath = '/friends';

/// Find friends: search, contacts and suggestions.
const String kFindFriendsPath = '$kFriendsPath/find';

/// Who can find the member, and sharing their progress.
const String kFriendsPrivacyPath = '$kFriendsPath/privacy';

/// The same, as the last step of setting up the app.
const String kFriendsPrivacySetupPath = '/friends-privacy';

/// One friend, or a request.
String friendPath(String friendId) =>
    '$kFriendsPath/${Uri.encodeComponent(friendId)}';

/// First path segment of an invite link: `/f/KH-ABC123`.
const String kInviteSegment = 'f';

/// The invite link for the member's [code]: it opens Friends with the code
/// filled in, ready to send a request.
Uri friendInviteLink(String code) =>
    Uri(scheme: 'https', host: AppLinks.host, path: '/$kInviteSegment/$code');

/// What the OS share sheet hands out to invite someone.
String friendInviteText(String code) =>
    'Add me as a friend on the Kharis app so we can read the Bible '
    'together: ${friendInviteLink(code)}';

/// `/f/:code`: in the app, Friends offers to send the request (or, signed
/// out, to create an account or log in first). In a browser, the app is
/// not installed: a page points to the App Store or Google Play.
final GoRoute friendInviteRoute = GoRoute(
  path: '/$kInviteSegment/:code',
  redirect: (context, state) => kIsWeb
      ? null
      : Uri(
          path: kFriendsPath,
          queryParameters: {'code': state.pathParameters['code']!},
        ).toString(),
  builder: (context, state) =>
      InviteLandingScreen(code: state.pathParameters['code']!),
);

/// Opens what [share] points at: the verse in the reader, the plan, or the
/// message in the player. Words on their own open nothing.
void openShare(BuildContext context, FriendShare share) {
  final target = share.target;
  if (target == null) return;
  switch (share.kind) {
    case ShareKind.verse:
      final location = verseLocation(target);
      if (location != null) unawaited(context.push(bibleReaderPath(location)));
    case ShareKind.plan:
      unawaited(context.push(planDetailPath(target)));
    case ShareKind.message:
      context.go('/${AppLinks.messageSegment}/${Uri.encodeComponent(target)}');
    case ShareKind.note:
      break;
  }
}

/// `JHN.3.16` as a reader location, or null when it is not one.
BibleLocation? verseLocation(String usfm) {
  final parts = usfm.split('.');
  if (parts.length != 3) return null;
  final chapter = int.tryParse(parts[1]);
  final verse = int.tryParse(parts[2]);
  if (chapter == null || verse == null) return null;
  return BibleLocation(parts[0], chapter, verseStart: verse, verseEnd: verse);
}

/// "Ade read day 7 of Gospel of John in 21 days".
String activitySentence(FriendActivity activity, Friend friend) {
  final plan = readingPlanById(activity.planId)?.title ?? 'a plan';
  final name = friend.firstName;
  return switch (activity.kind) {
    ActivityKind.startedPlan => '$name started $plan',
    ActivityKind.readDay =>
      '$name read day ${(activity.day ?? 0) + 1} of $plan',
    ActivityKind.finishedPlan => '$name finished $plan',
  };
}

/// "Just now", "12 min ago", "3 h ago", "Yesterday", then "Sun 15 Nov"
/// (with the year once it is not this one), as on My notes.
String friendsTimeLabel(DateTime at, DateTime now) {
  final age = now.difference(at);
  if (age.inSeconds < 60) return 'Just now';
  if (age.inMinutes < 60) return '${age.inMinutes} min ago';
  if (age.inHours < 24) return '${age.inHours} h ago';
  if (age.inDays == 1) return 'Yesterday';
  return DateFormat(
    at.year == now.year ? 'EEE d MMM' : 'd MMM yyyy',
  ).format(at);
}
