import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kharis_app/features/friends/providers/friends_providers.dart';

/// Friends has no report or block yet, which App Review requires of social
/// features, so a release build keeps it off unless FRIENDS_ENABLED is set,
/// even with the friends backend live and a member signed in.
void main() {
  late FriendsMode? savedOverride;

  setUp(() {
    savedOverride = debugFriendsModeOverride;
    debugFriendsModeOverride = null;
    debugFriendsAsRelease = true;
  });

  tearDown(() {
    debugFriendsModeOverride = savedOverride;
    debugFriendsAsRelease = false;
  });

  test('release: Friends is off with a live backend and a member', () {
    final container = ProviderContainer(
      overrides: [
        friendsBackendLiveProvider.overrideWith((ref) async => true),
        friendsMemberIdProvider.overrideWithValue('u-1'),
      ],
    );
    addTearDown(container.dispose);

    expect(kFriendsEnabled, isFalse);
    expect(container.read(friendsModeProvider), FriendsMode.off);
    expect(container.read(friendsEnabledProvider), isFalse);
  });
}
