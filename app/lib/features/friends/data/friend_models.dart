import 'package:flutter/foundation.dart';

/// Where someone stands with the member.
enum FriendStatus {
  /// Friends: they see each other's plans and can share with each other.
  friend,

  /// They asked to be friends; the member has not answered.
  incoming,

  /// The member asked; they have not answered.
  outgoing,
}

/// Another member the member is friends with, or has a request with.
@immutable
class Friend {
  const Friend({
    required this.id,
    required this.name,
    required this.status,
    required this.since,
    this.campus,
    this.planIds = const {},
    this.imageUrl,
  });

  final String id;
  final String name;
  final FriendStatus status;

  /// Their profile photo, when they have one.
  final String? imageUrl;

  /// When they became friends, or when the request was sent.
  final DateTime since;

  /// Their branch, for example "Kharis London".
  final String? campus;

  /// The reading plans they are on, by plan id. Only known for friends.
  final Set<String> planIds;

  bool get isFriend => status == FriendStatus.friend;

  /// The first letter of their name, for the avatar.
  String get initial => name.trim().isEmpty ? '?' : name.trim()[0];

  /// Their first name, for sentences: "Ade started …".
  String get firstName => name.trim().split(RegExp(r'\s+')).first;

  Friend copyWith({FriendStatus? status, DateTime? since}) => Friend(
    id: id,
    name: name,
    status: status ?? this.status,
    since: since ?? this.since,
    campus: campus,
    planIds: planIds,
    imageUrl: imageUrl,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'status': status.name,
    'since': since.toIso8601String(),
    if (campus != null) 'campus': campus,
    'planIds': planIds.toList()..sort(),
    if (imageUrl != null) 'imageUrl': imageUrl,
  };

  static Friend? fromJson(Object? json) {
    if (json case {
      'id': final String id,
      'name': final String name,
      'status': final String status,
      'since': final String since,
    }) {
      final parsed = DateTime.tryParse(since);
      final state = FriendStatus.values.asNameMap()[status];
      if (parsed == null || state == null) return null;
      return Friend(
        id: id,
        name: name,
        status: state,
        since: parsed,
        campus: json['campus'] as String?,
        planIds: {...?(json['planIds'] as List?)?.whereType<String>()},
        imageUrl: json['imageUrl'] as String?,
      );
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is Friend &&
      other.id == id &&
      other.name == name &&
      other.status == status &&
      other.since == since &&
      other.campus == campus &&
      other.imageUrl == imageUrl &&
      setEquals(other.planIds, planIds);

  @override
  int get hashCode => Object.hash(
    id,
    name,
    status,
    since,
    campus,
    imageUrl,
    Object.hashAllUnordered(planIds),
  );
}

/// What was shared.
enum ShareKind {
  /// A Bible verse, with its text.
  verse,

  /// An invitation to read a plan together.
  plan,

  /// A message (sermon).
  message,

  /// A few words of encouragement on their own.
  note,
}

/// Something to share, before it is sent.
@immutable
class ShareDraft {
  const ShareDraft._({
    required this.kind,
    this.target,
    this.title,
    this.body,
    this.note,
  });

  /// A verse: [reference] such as "John 3:16", its [text], the [version]
  /// read, and [usfm] such as `JHN.3.16` to open it.
  const ShareDraft.verse({
    required String usfm,
    required String reference,
    required String text,
    required String version,
    String? note,
  }) : this._(
         kind: ShareKind.verse,
         target: usfm,
         title: '$reference ($version)',
         body: text,
         note: note,
       );

  /// An invitation to the plan [planId], called [title].
  const ShareDraft.plan({
    required String planId,
    required String title,
    String? note,
  }) : this._(kind: ShareKind.plan, target: planId, title: title, note: note);

  /// The message [messageId] (its canonical id, as in `/m/<id>`).
  const ShareDraft.message({
    required String messageId,
    required String title,
    String? speaker,
    String? note,
  }) : this._(
         kind: ShareKind.message,
         target: messageId,
         title: title,
         body: speaker,
         note: note,
       );

  /// Words of encouragement on their own.
  const ShareDraft.note(String note) : this._(kind: ShareKind.note, note: note);

  final ShareKind kind;

  /// What it opens: a verse's `JHN.3.16`, a plan id or a message id.
  final String? target;

  /// A verse's reference, a plan's or a message's title.
  final String? title;

  /// A verse's text or a message's speaker.
  final String? body;

  /// What the sender wrote with it.
  final String? note;

  ShareDraft withNote(String? note) => ShareDraft._(
    kind: kind,
    target: target,
    title: title,
    body: body,
    note: note == null || note.trim().isEmpty ? null : note.trim(),
  );
}

/// Something shared between the member and one friend.
@immutable
class FriendShare {
  const FriendShare({
    required this.id,
    required this.friendId,
    required this.fromMe,
    required this.kind,
    required this.sentAt,
    this.target,
    this.title,
    this.body,
    this.note,
    this.liked = false,
    this.seen = true,
  });

  final String id;
  final String friendId;

  /// True when the member sent it, false when the friend did.
  final bool fromMe;
  final ShareKind kind;
  final DateTime sentAt;
  final String? target;
  final String? title;
  final String? body;
  final String? note;

  /// Whether the receiver liked it.
  final bool liked;

  /// For what the friend sent: whether the member has seen it.
  final bool seen;

  FriendShare copyWith({bool? liked, bool? seen}) => FriendShare(
    id: id,
    friendId: friendId,
    fromMe: fromMe,
    kind: kind,
    sentAt: sentAt,
    target: target,
    title: title,
    body: body,
    note: note,
    liked: liked ?? this.liked,
    seen: seen ?? this.seen,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'friendId': friendId,
    'fromMe': fromMe,
    'kind': kind.name,
    'sentAt': sentAt.toIso8601String(),
    if (target != null) 'target': target,
    if (title != null) 'title': title,
    if (body != null) 'body': body,
    if (note != null) 'note': note,
    'liked': liked,
    'seen': seen,
  };

  static FriendShare? fromJson(Object? json) {
    if (json case {
      'id': final String id,
      'friendId': final String friendId,
      'fromMe': final bool fromMe,
      'kind': final String kind,
      'sentAt': final String sentAt,
    }) {
      final parsed = DateTime.tryParse(sentAt);
      final shareKind = ShareKind.values.asNameMap()[kind];
      if (parsed == null || shareKind == null) return null;
      return FriendShare(
        id: id,
        friendId: friendId,
        fromMe: fromMe,
        kind: shareKind,
        sentAt: parsed,
        target: json['target'] as String?,
        title: json['title'] as String?,
        body: json['body'] as String?,
        note: json['note'] as String?,
        liked: json['liked'] == true,
        seen: json['seen'] != false,
      );
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is FriendShare &&
      other.id == id &&
      other.liked == liked &&
      other.seen == seen &&
      other.note == note &&
      other.sentAt == sentAt;

  @override
  int get hashCode => Object.hash(id, liked, seen, note, sentAt);
}

/// What a friend did that their friends can see.
enum ActivityKind {
  /// Started a plan.
  startedPlan,

  /// Read a day of a plan.
  readDay,

  /// Finished a plan.
  finishedPlan,
}

/// One thing a friend did, for the activity feed.
@immutable
class FriendActivity {
  const FriendActivity({
    required this.friendId,
    required this.kind,
    required this.planId,
    required this.at,
    this.day,
  });

  final String friendId;
  final ActivityKind kind;
  final String planId;
  final DateTime at;

  /// For [ActivityKind.readDay]: the day read, counted from 0.
  final int? day;

  Map<String, Object?> toJson() => {
    'friendId': friendId,
    'kind': kind.name,
    'planId': planId,
    'at': at.toIso8601String(),
    if (day != null) 'day': day,
  };

  static FriendActivity? fromJson(Object? json) {
    if (json case {
      'friendId': final String friendId,
      'kind': final String kind,
      'planId': final String planId,
      'at': final String at,
    }) {
      final parsed = DateTime.tryParse(at);
      final activityKind = ActivityKind.values.asNameMap()[kind];
      if (parsed == null || activityKind == null) return null;
      return FriendActivity(
        friendId: friendId,
        kind: activityKind,
        planId: planId,
        at: parsed,
        day: json['day'] as int?,
      );
    }
    return null;
  }
}

/// A note a friend wrote at a moment in a message.
@immutable
class FriendMessageNote {
  const FriendMessageNote({
    required this.friendId,
    required this.at,
    required this.text,
  });

  final String friendId;

  /// Where in the message, on its audio timeline.
  final Duration at;
  final String text;
}

/// How a friend request by code turned out.
enum AddFriendResult {
  /// Sent; it waits for them to accept.
  sent,

  /// They had already asked, so the two are now friends.
  accepted,

  /// Already friends, or a request is already waiting.
  already,

  /// The member's own code.
  self,

  /// No one has that code.
  notFound,
}

/// Where someone the member might add stands with them.
enum PersonRelation {
  none,
  friend,

  /// The member sent them a request.
  outgoing,

  /// They sent the member a request.
  incoming;

  static PersonRelation parse(Object? value) =>
      values.asNameMap()[value] ?? PersonRelation.none;
}

/// Why someone is in People You May Know.
enum SuggestionReason {
  /// Friends with the member's friends.
  mutual,

  /// In the member's contacts, or knows the same people.
  contacts,

  /// Joined the member's branch in the last two weeks.
  newHere,

  /// At the member's branch.
  branch,

  /// Someone from another branch, for variety.
  explore;

  static SuggestionReason parse(Object? value) => switch (value) {
    'mutual' => mutual,
    'contacts' => contacts,
    'new' => newHere,
    'branch' => branch,
    _ => explore,
  };
}

/// Another member found in search, contacts or suggestions: someone the
/// member could add.
@immutable
class FriendCandidate {
  const FriendCandidate({
    required this.id,
    required this.name,
    this.branch,
    this.imageUrl,
    this.relation = PersonRelation.none,
    this.reason,
    this.mutualCount = 0,
    this.mutualNames = const [],
  });

  final String id;

  /// First and last name.
  final String name;

  /// "Kharis London".
  final String? branch;
  final String? imageUrl;
  final PersonRelation relation;

  /// Only for suggestions.
  final SuggestionReason? reason;
  final int mutualCount;

  /// Up to three mutual friends' first names.
  final List<String> mutualNames;

  String get initial => name.trim().isEmpty ? '?' : name.trim()[0];

  /// The line under a suggestion's name: mutual friends on Kharis,
  /// "From your contacts", or their branch.
  String get reasonText {
    switch (reason) {
      // Names for up to three mutual friends; past that, how many.
      case SuggestionReason.mutual
          when mutualCount <= 3 && mutualNames.isNotEmpty:
        final names = mutualNames.take(mutualCount).toList();
        final others = mutualCount - names.length;
        final parts = [
          ...names,
          if (others > 0) '$others ${others == 1 ? 'other' : 'others'}',
        ];
        final joined = parts.length == 1
            ? parts.single
            : '${parts.sublist(0, parts.length - 1).join(', ')} and ${parts.last}';
        return 'Friends with $joined';
      case SuggestionReason.mutual:
        return mutualCount == 1
            ? '1 mutual friend'
            : '$mutualCount mutual friends';
      case SuggestionReason.contacts:
        return 'From your contacts';
      case SuggestionReason.newHere:
        return branch == null ? 'New at Kharis' : 'New at $branch';
      case SuggestionReason.branch:
      case SuggestionReason.explore:
      case null:
        return branch ?? 'Suggested for you';
    }
  }

  FriendCandidate copyWith({PersonRelation? relation}) => FriendCandidate(
    id: id,
    name: name,
    branch: branch,
    imageUrl: imageUrl,
    relation: relation ?? this.relation,
    reason: reason,
    mutualCount: mutualCount,
    mutualNames: mutualNames,
  );

  /// A person from the API: `{id, name, imageUrl, branch, relation?,
  /// reason?, mutualCount?, mutualNames?}`. Null without an id and a name.
  static FriendCandidate? fromApi(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final name = json['name'];
    if (id is! String || name is! String || id.isEmpty) return null;
    final reason = json['reason'];
    return FriendCandidate(
      id: id,
      name: name,
      branch: json['branch'] as String?,
      imageUrl: json['imageUrl'] as String?,
      relation: PersonRelation.parse(json['relation']),
      reason: reason == null ? null : SuggestionReason.parse(reason),
      mutualCount: (json['mutualCount'] as num?)?.toInt() ?? 0,
      mutualNames: [...?(json['mutualNames'] as List?)?.whereType<String>()],
    );
  }

  @override
  bool operator ==(Object other) =>
      other is FriendCandidate &&
      other.id == id &&
      other.relation == relation &&
      other.name == name;

  @override
  int get hashCode => Object.hash(id, relation, name);
}

/// One page of suggestions or search results. [nextCursor] is null at the
/// end.
@immutable
class CandidatePage {
  const CandidatePage(this.items, this.nextCursor);

  final List<FriendCandidate> items;
  final String? nextCursor;

  static const empty = CandidatePage([], null);
}

/// Who can find the member in search, suggestions and contacts. A friend
/// code works whatever this is.
enum Findability {
  everyone('everyone', 'Everyone', 'Anyone at Kharis can find you'),
  branch('branch', 'My branch', 'Only people at your branch can find you'),
  noOne('no_one', 'No one', 'Only people you give your code to can add you');

  const Findability(this.api, this.label, this.hint);

  /// Its name on the API.
  final String api;
  final String label;
  final String hint;

  static Findability parse(Object? value) =>
      values.where((f) => f.api == value).firstOrNull ?? Findability.everyone;
}

/// The member's Friends settings.
@immutable
class FriendsSettings {
  const FriendsSettings({
    this.findability = Findability.everyone,
    this.shareProgress = true,
    this.allowNudges = true,
  });

  final Findability findability;

  /// Friends see the member's plans and whether today's reading and message
  /// are done.
  final bool shareProgress;
  final bool allowNudges;

  FriendsSettings copyWith({
    Findability? findability,
    bool? shareProgress,
    bool? allowNudges,
  }) => FriendsSettings(
    findability: findability ?? this.findability,
    shareProgress: shareProgress ?? this.shareProgress,
    allowNudges: allowNudges ?? this.allowNudges,
  );

  static FriendsSettings fromApi(Object? json) {
    if (json is! Map) return const FriendsSettings();
    return FriendsSettings(
      findability: Findability.parse(json['findability']),
      shareProgress: json['shareProgress'] != false,
      allowNudges: json['allowNudges'] != false,
    );
  }

  Map<String, Object?> toJson() => {
    'findability': findability.api,
    'shareProgress': shareProgress,
    'allowNudges': allowNudges,
  };

  @override
  bool operator ==(Object other) =>
      other is FriendsSettings &&
      other.findability == findability &&
      other.shareProgress == shareProgress &&
      other.allowNudges == allowNudges;

  @override
  int get hashCode => Object.hash(findability, shareProgress, allowNudges);
}
