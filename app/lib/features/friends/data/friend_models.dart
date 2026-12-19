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
  });

  final String id;
  final String name;
  final FriendStatus status;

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
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'status': status.name,
    'since': since.toIso8601String(),
    if (campus != null) 'campus': campus,
    'planIds': planIds.toList()..sort(),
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
      setEquals(other.planIds, planIds);

  @override
  int get hashCode => Object.hash(
    id,
    name,
    status,
    since,
    campus,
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
