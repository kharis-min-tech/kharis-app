import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:kharis_app/features/onboarding/data/api_service.dart';
import 'package:kharis_app/shared/network/api_error.dart';
import 'package:kharis_app/shared/providers/auth_provider.dart';

/// One message in the member's Kharis inbox (`GET notification`): a direct
/// notification or a broadcast to their branch or the whole church.
@immutable
class InboxItem {
  const InboxItem({
    required this.id,
    required this.title,
    required this.body,
    required this.isRead,
    required this.createdAt,
    this.type,
    this.payload = const {},
  });

  final String id;
  final String title;
  final String body;
  final String? type;

  /// What the message is about, by [type]: a nudge's `nudgeId` and `kind`,
  /// a friend request's `userId`.
  final Map<String, Object?> payload;
  final bool isRead;
  final DateTime createdAt;

  /// From the API's item: `id, title, body, type, is_read, created_at`
  /// (snake_case; camelCase is read too). Null without an id.
  static InboxItem? fromApi(Object? raw) {
    if (raw is! Map) return null;
    String? text(List<String> keys) {
      for (final key in keys) {
        final value = raw[key];
        if (value is String && value.trim().isNotEmpty) return value.trim();
        if (value is num) return '$value';
      }
      return null;
    }

    final id = text(['id', 'notificationId', 'notification_id']);
    if (id == null) return null;
    final read = raw['is_read'] ?? raw['isRead'] ?? raw['read'];
    return InboxItem(
      id: id,
      title: text(['title']) ?? 'Kharis',
      body: text(['body', 'message']) ?? '',
      type: text(['type']),
      payload: raw['payload'] is Map
          ? Map<String, Object?>.from(raw['payload'] as Map)
          : const {},
      isRead: read == true || read == 1 || read == '1' || read == 'true',
      createdAt:
          DateTime.tryParse(
            text(['created_at', 'createdAt']) ?? '',
          )?.toLocal() ??
          DateTime.now(),
    );
  }

  InboxItem copyWith({bool? isRead}) => InboxItem(
    id: id,
    title: title,
    body: body,
    type: type,
    payload: payload,
    isRead: isRead ?? this.isRead,
    createdAt: createdAt,
  );
}

/// The member's inbox on the Kharis API. Signed-in requests, so a 401 ends
/// the session like any other ([ApiError]).
class InboxRepository {
  InboxRepository(this._api);

  final AuthApi _api;

  /// Newest first.
  Future<List<InboxItem>> fetch() async {
    final body = (await _api.notifications()).data;
    final data = body is Map ? body['data'] : body;
    final list = data is List
        ? data
        : data is Map && data['notifications'] is List
        ? data['notifications'] as List
        : const [];
    final items = list.map(InboxItem.fromApi).whereType<InboxItem>().toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return items;
  }

  Future<void> markRead(String id) => _api.markNotificationRead(id);
}

final inboxRepositoryProvider = Provider<InboxRepository>(
  (ref) => InboxRepository(ref.watch(authApiProvider)),
);

/// The signed-in member's inbox; empty for guests and signed-out sessions,
/// who have none. Reloads when the member changes.
final inboxProvider = AsyncNotifierProvider<InboxNotifier, List<InboxItem>>(
  InboxNotifier.new,
);

class InboxNotifier extends AsyncNotifier<List<InboxItem>> {
  @override
  Future<List<InboxItem>> build() async {
    final memberId = ref.watch(
      currentUserProvider.select((a) {
        final user = a.valueOrNull;
        return user == null || user.role == 'guest' || user.email.isEmpty
            ? null
            : user.id;
      }),
    );
    if (memberId == null) return const [];
    return ref.read(inboxRepositoryProvider).fetch();
  }

  /// Reloads from the API (pull to refresh, or a push arrived).
  Future<void> refresh() async {
    ref.invalidateSelf();
    await future.catchError((Object _) => const <InboxItem>[]);
  }

  /// Shows [id] as read at once, then tells the API. A failure is only
  /// logged: the next reload shows the API's state.
  Future<void> markRead(String id) async {
    final items = state.valueOrNull;
    if (items == null) return;
    final item = items.where((i) => i.id == id).firstOrNull;
    if (item == null || item.isRead) return;
    state = AsyncData([
      for (final i in items) i.id == id ? i.copyWith(isRead: true) : i,
    ]);
    try {
      await ref.read(inboxRepositoryProvider).markRead(id);
    } catch (e) {
      debugPrint('[inbox] mark read failed: ${ApiError.statusOf(e)}');
    }
  }
}

/// How many inbox items are unread.
final unreadInboxCountProvider = Provider<int>((ref) {
  final items = ref.watch(inboxProvider).valueOrNull ?? const [];
  return items.where((i) => !i.isRead).length;
});
