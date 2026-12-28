import 'friend_models.dart';
import 'nudges.dart';
import 'friends_repository.dart';

// SAMPLE DATA. Not real people: every name ends in "Sample", and Friends
// and Notes show a "Sample data" banner while these are on screen. Debug
// builds only, until the friends backend is live; release builds never see
// them.

/// People the stand-in finds by code: try `KH-GRACE1` or `KH-SAMUEL`.
const Map<String, FriendProfile> kSampleDirectory = {
  'KH-GRACE1': FriendProfile(
    id: 'sample-grace',
    name: 'Grace Sample',
    campus: 'Kharis London',
    planIds: {'psalms-30'},
  ),
  'KH-SAMUEL': FriendProfile(
    id: 'sample-samuel',
    name: 'Samuel Sample',
    campus: 'Kharis Chatham',
  ),
  'KH-RUTHSA': FriendProfile(
    id: 'sample-ruth',
    name: 'Ruth Sample',
    campus: 'Kharis London',
  ),
  'KH-JOSEPH': FriendProfile(
    id: 'sample-joseph',
    name: 'Joseph Sample',
    campus: 'Kharis London',
  ),
  'KH-MARYSA': FriendProfile(
    id: 'sample-mary',
    name: 'Mary Sample',
    campus: 'Kharis Phase 2',
  ),
  'KH-PETERS': FriendProfile(
    id: 'sample-peter',
    name: 'Peter Sample',
    campus: 'Kharis London',
  ),
  'KH-LYDIAS': FriendProfile(
    id: 'sample-lydia',
    name: 'Lydia Sample',
    campus: 'Kharis London',
  ),
};

/// Two friends, one waiting request, a few shares and some reading.
void seedSampleFriends(LocalFriendsRepository repository, DateTime now) {
  DateTime ago({int days = 0, int hours = 0}) =>
      now.subtract(Duration(days: days, hours: hours));

  repository.seed(
    friends: [
      Friend(
        id: 'sample-ade',
        name: 'Ade Sample',
        campus: 'Kharis London',
        status: FriendStatus.friend,
        since: ago(days: 40),
        planIds: const {'john-21', 'gospels-30'},
      ),
      Friend(
        id: 'sample-esther',
        name: 'Esther Sample',
        campus: 'Kharis London',
        status: FriendStatus.friend,
        since: ago(days: 12),
        planIds: const {'proverbs-31'},
      ),
      Friend(
        id: 'sample-david',
        name: 'David Sample',
        campus: 'Kharis Phase 2',
        status: FriendStatus.incoming,
        since: ago(hours: 5),
      ),
    ],
    shares: [
      FriendShare(
        id: 'sample-share-1',
        friendId: 'sample-ade',
        fromMe: false,
        kind: ShareKind.plan,
        sentAt: ago(days: 2),
        target: 'john-21',
        title: 'Gospel of John in 21 days',
        note: 'Want to read John with me this month?',
        seen: false,
      ),
      FriendShare(
        id: 'sample-share-2',
        friendId: 'sample-ade',
        fromMe: false,
        kind: ShareKind.verse,
        sentAt: ago(hours: 20),
        target: 'PHP.4.13',
        title: 'Philippians 4:13 (KJV)',
        body: 'I can do all things through Christ which strengtheneth me.',
        seen: false,
      ),
      FriendShare(
        id: 'sample-share-3',
        friendId: 'sample-esther',
        fromMe: false,
        kind: ShareKind.note,
        sentAt: ago(days: 3),
        note: 'Praying for you this week!',
      ),
    ],
    activity: [
      FriendActivity(
        friendId: 'sample-ade',
        kind: ActivityKind.readDay,
        planId: 'john-21',
        day: 6,
        at: ago(hours: 3),
      ),
      FriendActivity(
        friendId: 'sample-esther',
        kind: ActivityKind.startedPlan,
        planId: 'proverbs-31',
        at: ago(days: 1),
      ),
      FriendActivity(
        friendId: 'sample-ade',
        kind: ActivityKind.finishedPlan,
        planId: 'esther-10',
        at: ago(days: 9),
      ),
    ],
  );
}

/// Sample notes friends wrote on a message, the same on every message until
/// the friends backend shares real ones. Moments past a message's end are
/// left off by the player.
const List<FriendMessageNote> kSampleMessageNotes = [
  FriendMessageNote(
    friendId: 'sample-ade',
    at: Duration(minutes: 3, seconds: 10),
    text: 'Grace isn\u2019t earned, it\u2019s received. Needed this today.',
  ),
  FriendMessageNote(
    friendId: 'sample-esther',
    at: Duration(minutes: 12, seconds: 45),
    text: 'Writing this down for small group on Thursday \u{1F64C}',
  ),
  FriendMessageNote(
    friendId: 'sample-ade',
    at: Duration(minutes: 27, seconds: 30),
    text:
        'Listen back to this bit. The part about waiting on God really '
        'stayed with me. Waiting isn\u2019t wasted time: it\u2019s where '
        'He shapes us. I wrote down Isaiah 40:31 and I\u2019m going to read '
        'it every morning this week. They that wait upon the Lord shall '
        'renew their strength; they shall mount up with wings as eagles; '
        'they shall run, and not be weary; and they shall walk, and not '
        'faint. Let\u2019s talk about it on Sunday after service.',
  ),
  FriendMessageNote(
    friendId: 'sample-esther',
    at: Duration(minutes: 41, seconds: 5),
    text: 'Amen! Romans 8:28',
  ),
];

/// Sample notes friends wrote on verses, by verse number, the same in every
/// chapter until the friends backend shares real ones.
const Map<int, List<(String, String)>> kSampleVerseNotes = {
  3: [('sample-ade', 'Read this one slowly. It changes how the rest lands.')],
  9: [
    (
      'sample-esther',
      'My memory verse this month. Writing it on the fridge \u{1F64F}',
    ),
  ],
  16: [
    ('sample-ade', 'This is the verse I keep coming back to.'),
    (
      'sample-esther',
      'Shared this with my sister today. We talked for an hour about what '
          'it means to be loved like this, and why it is hard to believe '
          'sometimes. Praying it sinks in for both of us this week.',
    ),
  ],
};

/// The chapter each sample verse note sits in when Friends lists a friend's
/// notes, by verse number in [kSampleVerseNotes].
const Map<int, (String, int)> kSampleVerseNoteChapters = {
  3: ('PSA', 23),
  9: ('PHP', 4),
  16: ('JHN', 3),
};

/// Sample People You May Know, for debug builds until the friends backend
/// is live. Not real people.
const List<FriendCandidate> kSampleSuggestions = [
  FriendCandidate(
    id: 'sample-grace',
    name: 'Grace Sample',
    branch: 'Kharis London',
    reason: SuggestionReason.mutual,
    mutualCount: 2,
    mutualNames: ['Ade', 'Esther'],
  ),
  FriendCandidate(
    id: 'sample-samuel',
    name: 'Samuel Sample',
    branch: 'Kharis Chatham',
    reason: SuggestionReason.contacts,
  ),
  FriendCandidate(
    id: 'sample-ruth',
    name: 'Ruth Sample',
    branch: 'Kharis London',
    reason: SuggestionReason.newHere,
  ),
  FriendCandidate(
    id: 'sample-joseph',
    name: 'Joseph Sample',
    branch: 'Kharis London',
    reason: SuggestionReason.mutual,
    mutualCount: 1,
    mutualNames: ['Ade'],
  ),
  FriendCandidate(
    id: 'sample-mary',
    name: 'Mary Sample',
    branch: 'Kharis Phase 2',
    reason: SuggestionReason.explore,
  ),
  FriendCandidate(
    id: 'sample-peter',
    name: 'Peter Sample',
    branch: 'Kharis London',
    reason: SuggestionReason.branch,
  ),
  FriendCandidate(
    id: 'sample-lydia',
    name: 'Lydia Sample',
    branch: 'Kharis London',
    reason: SuggestionReason.contacts,
  ),
];

/// Sample days for the sample friends, until the friends backend is live:
/// Ade has read but not listened, Esther has done neither. Not real people.
const List<FriendProgress> kSampleProgress = [
  FriendProgress(
    friendId: 'sample-ade',
    read: true,
    listened: false,
    canNudge: true,
  ),
  FriendProgress(
    friendId: 'sample-esther',
    read: false,
    listened: false,
    canNudge: true,
  ),
];
