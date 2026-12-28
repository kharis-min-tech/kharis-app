import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

/// One note as the Kharis API keeps it: a message notepad, a general note
/// or a verse note. [id] is the app's own id: the note's id, or
/// `verse.JHN.3.16` for a verse note.
@immutable
class ServerNote {
  const ServerNote({
    required this.id,
    required this.kind,
    required this.body,
    required this.updatedAt,
    this.createdAt,
    this.messageId,
    this.messageTitle,
    this.positionMs,
    this.book,
    this.chapter,
    this.verse,
    this.verseText,
    this.version,
  });

  final String id;

  /// `message`, `verse` or `general`.
  final String kind;
  final String body;
  final DateTime updatedAt;
  final DateTime? createdAt;
  final String? messageId;
  final String? messageTitle;
  final int? positionMs;
  final String? book;
  final int? chapter;
  final int? verse;
  final String? verseText;
  final String? version;

  /// What is sent and remembered: a change to any of it is a new version.
  Map<String, Object?> toApi() => {
    'kind': kind,
    'body': body,
    'messageId': messageId,
    'messageTitle': messageTitle,
    'positionMs': positionMs,
    'book': book,
    'chapter': chapter,
    'verse': verse,
    'verseText': verseText,
    'version': version,
    if (createdAt != null) 'createdAt': createdAt!.toUtc().toIso8601String(),
    'updatedAt': updatedAt.toUtc().toIso8601String(),
  };

  /// What makes two versions the same note: everything but the times.
  String get fingerprint => jsonEncode({...toApi()}..remove('updatedAt'));

  static ServerNote? fromApi(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final kind = json['kind'];
    final body = json['body'];
    final updated = DateTime.tryParse('${json['updatedAt']}');
    if (id is! String || kind is! String || body is! String) return null;
    if (updated == null) return null;
    return ServerNote(
      id: id,
      kind: kind,
      body: body,
      updatedAt: updated,
      createdAt: DateTime.tryParse('${json['createdAt']}'),
      messageId: json['messageId'] as String?,
      messageTitle: json['messageTitle'] as String?,
      positionMs: (json['positionMs'] as num?)?.toInt(),
      book: json['book'] as String?,
      chapter: (json['chapter'] as num?)?.toInt(),
      verse: (json['verse'] as num?)?.toInt(),
      verseText: json['verseText'] as String?,
      version: json['version'] as String?,
    );
  }
}

/// Keeps the member's notes on the phone and on the Kharis API the same.
///
/// The phone stays the place notes are written (it works offline); this
/// mirrors them. On [pull] the server's notes come down: a note the phone
/// does not have, or has an older copy of, is written to the phone, and a
/// note the server no longer has (deleted on another phone) is deleted
/// here. On [push] each note that changed since it was last sent goes up,
/// and one deleted here is deleted there. What was last sent is remembered
/// (by [load] and [store]), so nothing goes twice and a failure is tried
/// again on the next change.
class NoteServerSync {
  NoteServerSync({
    required this.readLocal,
    required this.writeLocal,
    required this.deleteLocal,
    required this.fetch,
    required this.save,
    required this.remove,
    required this.load,
    required this.store,
  });

  /// Every note on the phone.
  final List<ServerNote> Function() readLocal;
  final Future<void> Function(ServerNote note) writeLocal;
  final Future<void> Function(String id) deleteLocal;

  /// Every note on the server.
  final Future<List<ServerNote>> Function() fetch;
  final Future<void> Function(ServerNote note) save;
  final Future<void> Function(String id) remove;

  /// The fingerprints last sent, by note id, as JSON.
  final Object? Function() load;
  final void Function(String json) store;

  bool _running = false;
  bool _again = false;
  Timer? _debounce;

  Map<String, String> _synced() {
    final raw = load();
    if (raw is! String) return {};
    try {
      final json = jsonDecode(raw);
      return json is Map
          ? {
              for (final MapEntry(:key, :value) in json.entries)
                if (key is String && value is String) key: value,
            }
          : {};
    } on FormatException {
      return {};
    }
  }

  /// Brings the server's notes down, then sends the phone's up.
  Future<void> pull() => _run(() async {
    final synced = _synced();
    final server = await fetch();
    final local = {for (final n in readLocal()) n.id: n};
    final onServer = {for (final n in server) n.id: n};

    for (final note in server) {
      final mine = local[note.id];
      if (mine == null || note.updatedAt.isAfter(mine.updatedAt)) {
        if (mine == null || mine.fingerprint != note.fingerprint) {
          await writeLocal(note);
        }
      }
      synced[note.id] = note.fingerprint;
    }
    // Sent before, gone from the server since: deleted on another phone.
    for (final id in [...synced.keys]) {
      if (onServer.containsKey(id)) continue;
      if (local.containsKey(id)) await deleteLocal(id);
      synced.remove(id);
    }
    store(jsonEncode(synced));
    await _push();
  });

  /// Sends what changed on the phone, a moment after the last change.
  void schedulePush() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 2), () => unawaited(push()));
  }

  /// Sends what changed on the phone now.
  Future<void> push() => _run(_push);

  Future<void> _push() async {
    final synced = _synced();
    final local = readLocal();
    final ids = {for (final n in local) n.id};
    for (final note in local) {
      if (synced[note.id] == note.fingerprint) continue;
      try {
        await save(note);
        synced[note.id] = note.fingerprint;
      } catch (error) {
        debugPrint('[notes] saving ${note.id} failed: $error');
      }
    }
    for (final id in [...synced.keys]) {
      if (ids.contains(id)) continue;
      try {
        await remove(id);
        synced.remove(id);
      } catch (error) {
        debugPrint('[notes] deleting $id failed: $error');
      }
    }
    store(jsonEncode(synced));
  }

  /// One at a time; a call while one runs runs again after it.
  Future<void> _run(Future<void> Function() body) async {
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    try {
      do {
        _again = false;
        await body();
      } while (_again);
    } catch (error) {
      debugPrint('[notes] sync failed: $error');
    } finally {
      _running = false;
    }
  }

  void dispose() => _debounce?.cancel();
}
