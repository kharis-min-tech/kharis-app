import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'package:kharis_app/core/services/cache_service.dart';

import 'friend_models.dart';

/// The member's friends, their requests, what they share with each other and
/// what friends have been reading.
///
/// Reads are synchronous snapshots; [changes] ticks after every change, so a
/// provider can rebuild. Writes return futures because the server answers
/// them. `ApiFriendsRepository` is the Kharis API's; [LocalFriendsRepository]
/// keeps sample friends on this device for debug builds until the friends
/// backend is live.
abstract class FriendsRepository {
  /// Ticks whenever anything here changes.
  ValueListenable<int> get changes;

  /// The member's own code, which a friend types (or opens as a link) to
  /// send them a request.
  String get myCode;

  /// Everyone the member is friends with or has a request with.
  List<Friend> get people;

  /// What the member and their friends have shared, oldest first.
  List<FriendShare> get shares;

  /// What friends have been reading, newest first.
  List<FriendActivity> get activity;

  /// Sends a friend request to whoever has [code].
  Future<AddFriendResult> sendRequest(String code);

  /// Sends a friend request to [userId], found in search, contacts or
  /// suggestions.
  Future<AddFriendResult> requestUser(String userId);

  /// Loads the latest from the server. Nothing to do on this device only.
  Future<void> refresh();

  /// Accepts [friendId]'s request.
  Future<void> accept(String friendId);

  /// Declines [friendId]'s request.
  Future<void> decline(String friendId);

  /// Takes back the member's request to [friendId].
  Future<void> cancel(String friendId);

  /// Stops being friends with [friendId], forgetting what they shared.
  Future<void> remove(String friendId);

  /// Shares [draft] with each of [friendIds].
  Future<void> share(Set<String> friendIds, ShareDraft draft);

  /// Likes or unlikes what a friend shared.
  Future<void> setLiked(String shareId, {required bool liked});

  /// Marks everything [friendId] shared as seen.
  Future<void> markSeen(String friendId);
}

/// Normalises a typed code: capitals, no spaces, and the `KH-` prefix
/// whether or not it was typed.
String normalizeFriendCode(String raw) {
  final bare = raw.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
  final body = bare.startsWith('KH') ? bare.substring(2) : bare;
  return 'KH-$body';
}

/// A profile the stand-in can find by code, in place of a server lookup.
@immutable
class FriendProfile {
  const FriendProfile({
    required this.id,
    required this.name,
    this.campus,
    this.planIds = const {},
  });

  final String id;
  final String name;
  final String? campus;
  final Set<String> planIds;
}

/// [FriendsRepository] on this device only, until the friends backend
/// exists. Nothing reaches another phone: a request stays waiting, and
/// shares are kept here. Codes are looked up in [directory], which is empty
/// in release builds.
class LocalFriendsRepository implements FriendsRepository {
  LocalFriendsRepository(
    this._cache, {
    this.directory = const {},
    DateTime Function()? clock,
    Random? random,
  }) : _clock = clock ?? DateTime.now,
       _random = random ?? Random();

  final CacheService _cache;
  final DateTime Function() _clock;
  final Random _random;

  /// Profiles by code, in place of a server lookup.
  final Map<String, FriendProfile> directory;

  /// Preference key of everything here, as one JSON object. Renamed with
  /// the sample people, so phones holding the old ones seed again.
  static const String key = 'friends_sample';

  final ValueNotifier<int> _changes = ValueNotifier(0);

  @override
  ValueListenable<int> get changes => _changes;

  _State? _state;

  _State get _s => _state ??= _decode();

  /// Whether anything has been saved yet, so sample data seeds only once.
  bool get isEmpty => _cache.getPreference<Object?>(key, null) == null;

  @override
  String get myCode {
    final s = _s;
    if (s.code == null) {
      const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
      s.code =
          'KH-${List.generate(6, (_) => alphabet[_random.nextInt(alphabet.length)]).join()}';
      _save();
    }
    return s.code!;
  }

  @override
  List<Friend> get people => List.unmodifiable(_s.people.values);

  @override
  List<FriendShare> get shares => List.unmodifiable(_s.shares);

  @override
  List<FriendActivity> get activity =>
      List.unmodifiable(_s.activity..sort((a, b) => b.at.compareTo(a.at)));

  @override
  Future<AddFriendResult> sendRequest(String code) async {
    final normalized = normalizeFriendCode(code);
    if (normalized == myCode) return AddFriendResult.self;
    final profile = directory[normalized];
    if (profile == null) return AddFriendResult.notFound;
    final existing = _s.people[profile.id];
    if (existing?.status == FriendStatus.incoming) {
      await accept(profile.id);
      return AddFriendResult.accepted;
    }
    if (existing != null) return AddFriendResult.already;
    _s.people[profile.id] = Friend(
      id: profile.id,
      name: profile.name,
      campus: profile.campus,
      status: FriendStatus.outgoing,
      since: _clock(),
    );
    _save();
    return AddFriendResult.sent;
  }

  @override
  Future<AddFriendResult> requestUser(String userId) async {
    final profile = directory.values.where((p) => p.id == userId).firstOrNull;
    if (profile == null) return AddFriendResult.notFound;
    for (final entry in directory.entries) {
      if (entry.value.id == userId) return sendRequest(entry.key);
    }
    return AddFriendResult.notFound;
  }

  @override
  Future<void> refresh() async {}

  @override
  Future<void> accept(String friendId) async {
    final friend = _s.people[friendId];
    if (friend?.status != FriendStatus.incoming) return;
    _s.people[friendId] = friend!.copyWith(
      status: FriendStatus.friend,
      since: _clock(),
    );
    _save();
  }

  @override
  Future<void> decline(String friendId) =>
      _drop(friendId, FriendStatus.incoming);

  @override
  Future<void> cancel(String friendId) =>
      _drop(friendId, FriendStatus.outgoing);

  @override
  Future<void> remove(String friendId) async {
    if (_s.people.remove(friendId) == null) return;
    _s.shares.removeWhere((s) => s.friendId == friendId);
    _s.activity.removeWhere((a) => a.friendId == friendId);
    _save();
  }

  Future<void> _drop(String friendId, FriendStatus status) async {
    if (_s.people[friendId]?.status != status) return;
    _s.people.remove(friendId);
    _save();
  }

  @override
  Future<void> share(Set<String> friendIds, ShareDraft draft) async {
    final now = _clock();
    var added = false;
    for (final id in friendIds) {
      if (_s.people[id]?.isFriend != true) continue;
      _s.shares.add(
        FriendShare(
          id: '${now.microsecondsSinceEpoch}-$id-${_random.nextInt(1 << 32)}',
          friendId: id,
          fromMe: true,
          kind: draft.kind,
          sentAt: now,
          target: draft.target,
          title: draft.title,
          body: draft.body,
          note: draft.note,
        ),
      );
      added = true;
    }
    if (added) _save();
  }

  @override
  Future<void> setLiked(String shareId, {required bool liked}) async {
    final i = _s.shares.indexWhere((s) => s.id == shareId);
    if (i < 0 || _s.shares[i].liked == liked) return;
    _s.shares[i] = _s.shares[i].copyWith(liked: liked);
    _save();
  }

  @override
  Future<void> markSeen(String friendId) async {
    var changed = false;
    for (var i = 0; i < _s.shares.length; i++) {
      final share = _s.shares[i];
      if (share.friendId == friendId && !share.fromMe && !share.seen) {
        _s.shares[i] = share.copyWith(seen: true);
        changed = true;
      }
    }
    if (changed) _save();
  }

  /// Adds [friends], [shares] and [activity] as if they came from the
  /// server: sample data for debug builds and tests.
  void seed({
    List<Friend> friends = const [],
    List<FriendShare> shares = const [],
    List<FriendActivity> activity = const [],
  }) {
    for (final f in friends) {
      _s.people[f.id] = f;
    }
    _s.shares.addAll(shares);
    _s.activity.addAll(activity);
    _save();
  }

  _State _decode() {
    final raw = _cache.getPreference<Object?>(key, null);
    final state = _State();
    if (raw is! String) return state;
    try {
      final json = jsonDecode(raw);
      if (json is! Map<String, dynamic>) return state;
      state.code = json['code'] as String?;
      for (final f in (json['people'] as List? ?? const [])) {
        if (Friend.fromJson(f) case final friend?) {
          state.people[friend.id] = friend;
        }
      }
      for (final s in (json['shares'] as List? ?? const [])) {
        if (FriendShare.fromJson(s) case final share?) state.shares.add(share);
      }
      for (final a in (json['activity'] as List? ?? const [])) {
        if (FriendActivity.fromJson(a) case final act?) state.activity.add(act);
      }
    } on FormatException {
      return _State();
    }
    return state;
  }

  void _save() {
    final s = _s;
    _cache.cachePreference(
      key,
      jsonEncode({
        'code': s.code,
        'people': [for (final f in s.people.values) f.toJson()],
        'shares': [for (final x in s.shares) x.toJson()],
        'activity': [for (final a in s.activity) a.toJson()],
      }),
    );
    _changes.value++;
  }
}

class _State {
  String? code;
  final Map<String, Friend> people = {};
  final List<FriendShare> shares = [];
  final List<FriendActivity> activity = [];
}
