import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import 'package:kharis_app/core/constants/api_config.dart';
import 'package:kharis_app/shared/network/network_request.dart';

/// What a nudge is about.
enum NudgeKind {
  reading,
  message,
  both;

  static NudgeKind parse(Object? value) =>
      values.asNameMap()[value] ?? NudgeKind.reading;
}

/// One thing a nudge can say.
@immutable
class NudgePreset {
  const NudgePreset(this.id, this.kind, this.text);

  final String id;
  final NudgeKind kind;
  final String text;
}

/// A one-tap reply to a nudge.
@immutable
class NudgeReply {
  const NudgeReply(this.id, this.text);

  final String id;
  final String text;
}

/// What nudges and replies can say, until the API's list arrives. The same
/// as the API's `src/modules/nudges/presets.js`.
const List<NudgePreset> kNudgePresets = [
  NudgePreset(
    'reading-1',
    NudgeKind.reading,
    "Have you read today's passage yet? 📖",
  ),
  NudgePreset(
    'reading-2',
    NudgeKind.reading,
    "I've just read today's passage. Read it with me?",
  ),
  NudgePreset('reading-3', NudgeKind.reading, "Don't miss today's reading 🙏"),
  NudgePreset(
    'message-1',
    NudgeKind.message,
    'Have you listened to the latest message yet? 🎧',
  ),
  NudgePreset(
    'message-2',
    NudgeKind.message,
    'This message is so good. Give it a listen!',
  ),
  NudgePreset(
    'both-1',
    NudgeKind.both,
    "Today's reading and the latest message are waiting for you 🙌",
  ),
];

const List<NudgeReply> kNudgeReplies = [
  NudgeReply('thanks', 'Thanks for the nudge! 🙏'),
  NudgeReply('on_it', 'On it! 👍'),
];

/// The presets a nudge can use for a friend who has, or has not, [read]
/// and [listened] today.
List<NudgePreset> presetsFor(
  List<NudgePreset> presets, {
  required bool read,
  required bool listened,
}) => [
  for (final p in presets)
    if (switch (p.kind) {
      NudgeKind.reading => !read,
      NudgeKind.message => !listened,
      NudgeKind.both => !read && !listened,
    })
      p,
];

/// The set phrase a one-tap nudge sends, for what [progress] has left: the
/// reading and the message together, or just the one left. Null when both
/// are done.
NudgePreset? nudgePresetFor(
  FriendProgress progress, {
  List<NudgePreset> presets = kNudgePresets,
}) {
  final kind = !progress.read && !progress.listened
      ? NudgeKind.both
      : !progress.read
      ? NudgeKind.reading
      : !progress.listened
      ? NudgeKind.message
      : null;
  if (kind == null) return null;
  return presets.where((p) => p.kind == kind).firstOrNull;
}

/// A friend's day, as far as nudges go.
@immutable
class FriendProgress {
  const FriendProgress({
    required this.friendId,
    required this.read,
    required this.listened,
    required this.canNudge,
    this.nudgedByMe = false,
  });

  final String friendId;

  /// Today's reading marked read.
  final bool read;

  /// The latest message listened to.
  final bool listened;

  /// No nudge yet today and something left to do.
  final bool canNudge;
  final bool nudgedByMe;

  FriendProgress copyWith({bool? canNudge, bool? nudgedByMe}) => FriendProgress(
    friendId: friendId,
    read: read,
    listened: listened,
    canNudge: canNudge ?? this.canNudge,
    nudgedByMe: nudgedByMe ?? this.nudgedByMe,
  );

  static FriendProgress? fromApi(Object? json) {
    if (json is! Map || json['friendId'] is! String) return null;
    return FriendProgress(
      friendId: json['friendId'] as String,
      read: json['read'] == true,
      listened: json['listened'] == true,
      canNudge: json['canNudge'] == true,
      nudgedByMe: json['nudgedByMe'] == true,
    );
  }
}

/// The Kharis API's nudge endpoints (`nudges/*`, `friends/progress`,
/// `activity/today`). Signed-in requests only.
class NudgesApi {
  NudgesApi({HttpService? http})
    : _http =
          http ?? HttpService(baseUrl: AppURL.baseUrl, hasAuthorization: true);

  final HttpService _http;

  static Object? data(Response response) {
    final body = response.data;
    return body is Map ? body['data'] : body;
  }

  /// Today's reading was marked read, or the latest message listened to,
  /// on the member's own [localDate] (`2026-12-28`).
  Future<Response> recordToday({
    required String localDate,
    String? timeZone,
    bool? read,
    bool? listened,
  }) => _http.post(
    'activity/today',
    data: {
      'localDate': localDate,
      'timeZone': ?timeZone,
      'read': ?read,
      'listened': ?listened,
    },
  );

  /// Friends who can be nudged, and how their day is going.
  Future<Response> progress() => _http.getRequest('friends/progress');

  Future<Response> presets() => _http.getRequest('nudges/presets');

  Future<Response> send({required String friendId, required String preset}) =>
      _http.post('nudges', data: {'friendId': friendId, 'preset': preset});

  Future<Response> reply(String nudgeId, String reply) => _http.post(
    'nudges/${Uri.encodeComponent(nudgeId)}/reply',
    data: {'reply': reply},
  );

  /// `{userIds}`: friends whose nudges the member muted.
  Future<Response> mutes() => _http.getRequest('nudges/mutes');

  Future<Response> mute(String userId) =>
      _http.put('nudges/mutes/${Uri.encodeComponent(userId)}');

  Future<Response> unmute(String userId) =>
      _http.delete('nudges/mutes/${Uri.encodeComponent(userId)}');
}
