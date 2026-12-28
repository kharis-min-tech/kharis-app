import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'package:kharis_app/core/services/cache_service.dart';
import 'package:kharis_app/shared/network/api_error.dart';

import 'friend_models.dart';
import 'friends_api.dart';
import 'friends_repository.dart';

/// [FriendsRepository] on the Kharis API: friends, requests, shares and what
/// friends are reading, for the signed-in member.
///
/// The last answer is kept on this device (one preference per member), so
/// Friends opens at once and offline; [refresh] then brings it up to date.
/// Answers and accepts show at once and are undone if the API refuses them.
class ApiFriendsRepository implements FriendsRepository {
  ApiFriendsRepository(this._api, this._cache, {required this.memberId}) {
    _load();
  }

  final FriendsApi _api;
  final CacheService _cache;

  /// The signed-in member, whose snapshot this is.
  final String memberId;

  final ValueNotifier<int> _changes = ValueNotifier(0);

  String? _code;
  Map<String, Friend> _people = {};
  List<FriendShare> _shares = [];
  List<FriendActivity> _activity = [];

  Future<void>? _refreshing;

  String get _key => 'friends_api.$memberId';

  @override
  ValueListenable<int> get changes => _changes;

  @override
  String get myCode => _code ?? '';

  @override
  List<Friend> get people => List.unmodifiable(_people.values);

  @override
  List<FriendShare> get shares => List.unmodifiable(_shares);

  @override
  List<FriendActivity> get activity => List.unmodifiable(_activity);

  /// Friends, shares and activity, together. Calls while one is under way
  /// share it.
  @override
  Future<void> refresh() =>
      _refreshing ??= _fetch().whenComplete(() => _refreshing = null);

  Future<void> _fetch() async {
    try {
      final (friends, shares, activity) = await (
        _api.friends(),
        _api.shares(),
        _api.activity(),
      ).wait;
      final data = FriendsApi.data(friends);
      if (data is Map) {
        _code = data['code'] as String? ?? _code;
        _people = {
          for (final friend in [
            for (final raw in (data['people'] as List? ?? const []))
              ?friendFromApi(raw),
          ])
            friend.id: friend,
        };
      }
      _shares = [
        for (final raw in (FriendsApi.data(shares) as List? ?? const []))
          ?FriendShare.fromJson(raw),
      ];
      _activity = [
        for (final raw in (FriendsApi.data(activity) as List? ?? const []))
          ?FriendActivity.fromJson(raw),
      ]..sort((a, b) => b.at.compareTo(a.at));
      _save();
    } catch (error) {
      // Offline or the API is down: the saved snapshot stays on screen.
      final failure = error is ParallelWaitError ? error.errors : error;
      debugPrint('[friends] refresh failed: $failure');
    }
  }

  @override
  Future<AddFriendResult> sendRequest(String code) =>
      _request(code: normalizeFriendCode(code));

  @override
  Future<AddFriendResult> requestUser(String userId) =>
      _request(userId: userId);

  Future<AddFriendResult> _request({String? userId, String? code}) async {
    if (code != null && code == _code) return AddFriendResult.self;
    final response = await _api.sendRequest(userId: userId, code: code);
    final data = FriendsApi.data(response);
    final result = data is Map
        ? AddFriendResult.values.asNameMap()[data['result']]
        : null;
    unawaited(refresh());
    return result ?? AddFriendResult.notFound;
  }

  @override
  Future<void> accept(String friendId) => _answer(
    friendId,
    FriendStatus.incoming,
    (f) => f.copyWith(status: FriendStatus.friend, since: DateTime.now()),
    () => _api.accept(friendId),
  );

  @override
  Future<void> decline(String friendId) => _answer(
    friendId,
    FriendStatus.incoming,
    null,
    () => _api.decline(friendId),
  );

  @override
  Future<void> cancel(String friendId) => _answer(
    friendId,
    FriendStatus.outgoing,
    null,
    () => _api.cancelRequest(friendId),
  );

  @override
  Future<void> remove(String friendId) async {
    final before = _people[friendId];
    if (before == null) return;
    final shares = _shares;
    final activity = _activity;
    _people = {..._people}..remove(friendId);
    _shares = [
      for (final s in _shares)
        if (s.friendId != friendId) s,
    ];
    _activity = [
      for (final a in _activity)
        if (a.friendId != friendId) a,
    ];
    _save();
    try {
      await _api.remove(friendId);
    } catch (_) {
      _people = {..._people, friendId: before};
      _shares = shares;
      _activity = activity;
      _save();
      rethrow;
    }
  }

  /// Shows the answer at once ([after] null removes them), tells the API,
  /// and puts things back if it refuses.
  Future<void> _answer(
    String friendId,
    FriendStatus from,
    Friend Function(Friend)? after,
    Future<Object?> Function() call,
  ) async {
    final before = _people[friendId];
    if (before?.status != from) return;
    final next = after?.call(before!);
    _people = {..._people}..remove(friendId);
    if (next != null) _people[friendId] = next;
    _save();
    try {
      await call();
      if (next != null) unawaited(refresh());
    } catch (error) {
      _people = {..._people, friendId: before!};
      _save();
      // Already answered somewhere else: the server's state wins.
      if (ApiError.statusOf(error) == 404) {
        unawaited(refresh());
        return;
      }
      rethrow;
    }
  }

  @override
  Future<void> share(Set<String> friendIds, ShareDraft draft) async {
    final to = [
      for (final id in friendIds)
        if (_people[id]?.isFriend == true) id,
    ];
    if (to.isEmpty) return;
    await _api.share({
      'friendIds': to,
      'kind': draft.kind.name,
      'target': draft.target,
      'title': draft.title,
      'body': draft.body,
      'note': draft.note,
    });
    unawaited(refresh());
  }

  @override
  Future<void> setLiked(String shareId, {required bool liked}) async {
    final i = _shares.indexWhere((s) => s.id == shareId);
    if (i < 0 || _shares[i].liked == liked) return;
    final before = _shares[i];
    _shares = [..._shares]..[i] = before.copyWith(liked: liked);
    _save();
    try {
      await _api.setLiked(shareId, liked: liked);
    } catch (_) {
      final j = _shares.indexWhere((s) => s.id == shareId);
      if (j >= 0) _shares = [..._shares]..[j] = before;
      _save();
      rethrow;
    }
  }

  @override
  Future<void> markSeen(String friendId) async {
    final unseen = _shares.any(
      (s) => s.friendId == friendId && !s.fromMe && !s.seen,
    );
    if (!unseen) return;
    _shares = [
      for (final s in _shares)
        s.friendId == friendId && !s.fromMe ? s.copyWith(seen: true) : s,
    ];
    _save();
    try {
      await _api.markSeen(friendId);
    } catch (error) {
      // Seen again next time; nothing to undo on screen.
      debugPrint('[friends] mark seen failed: ${ApiError.statusOf(error)}');
    }
  }

  void _load() {
    final raw = _cache.getPreference<Object?>(_key, null);
    if (raw is! String) return;
    try {
      final json = jsonDecode(raw);
      if (json is! Map) return;
      _code = json['code'] as String?;
      _people = {
        for (final friend in [
          for (final f in (json['people'] as List? ?? const []))
            ?Friend.fromJson(f),
        ])
          friend.id: friend,
      };
      _shares = [
        for (final s in (json['shares'] as List? ?? const []))
          ?FriendShare.fromJson(s),
      ];
      _activity = [
        for (final a in (json['activity'] as List? ?? const []))
          ?FriendActivity.fromJson(a),
      ];
    } on FormatException {
      return;
    }
  }

  void _save() {
    _cache.cachePreference(
      _key,
      jsonEncode({
        'code': _code,
        'people': [for (final f in _people.values) f.toJson()],
        'shares': [for (final s in _shares) s.toJson()],
        'activity': [for (final a in _activity) a.toJson()],
      }),
    );
    _changes.value++;
  }
}

/// A person from `GET friends`: `{id, name, imageUrl, branch, status, since,
/// planIds}`. Null when something it needs is missing.
Friend? friendFromApi(Object? raw) {
  if (raw is! Map) return null;
  final id = raw['id'];
  final name = raw['name'];
  final status = FriendStatus.values.asNameMap()[raw['status']];
  if (id is! String || name is! String || status == null) return null;
  final since = DateTime.tryParse('${raw['since']}')?.toLocal();
  return Friend(
    id: id,
    name: name,
    status: status,
    since: since ?? DateTime.now(),
    campus: raw['branch'] as String?,
    imageUrl: raw['imageUrl'] as String?,
    planIds: {...?(raw['planIds'] as List?)?.whereType<String>()},
  );
}
