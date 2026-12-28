import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/friend_models.dart';
import 'friends_providers.dart';

/// People You May Know so far, and whether there are more.
@immutable
class SuggestionsState {
  const SuggestionsState({
    this.items = const [],
    this.nextCursor,
    this.loadingMore = false,
  });

  final List<FriendCandidate> items;
  final String? nextCursor;
  final bool loadingMore;

  bool get hasMore => nextCursor != null;

  SuggestionsState copyWith({
    List<FriendCandidate>? items,
    String? Function()? nextCursor,
    bool? loadingMore,
  }) => SuggestionsState(
    items: items ?? this.items,
    nextCursor: nextCursor == null ? this.nextCursor : nextCursor(),
    loadingMore: loadingMore ?? this.loadingMore,
  );
}

/// People You May Know, shared by Home and Friends: they scroll without end
/// ([loadMore]), Add leaves the card saying "Requested", Remove takes it
/// away, and the cards that were on screen are reported in batches so ones
/// that are never tapped sink.
final friendSuggestionsProvider =
    AsyncNotifierProvider<FriendSuggestionsNotifier, SuggestionsState>(
      FriendSuggestionsNotifier.new,
    );

class FriendSuggestionsNotifier extends AsyncNotifier<SuggestionsState> {
  final Set<String> _seen = {};
  final Set<String> _reported = {};
  Timer? _flush;

  @override
  Future<SuggestionsState> build() async {
    ref.onDispose(() => _flush?.cancel());
    final mode = ref.watch(friendsModeProvider);
    if (mode == FriendsMode.off || mode == FriendsMode.signedOut) {
      return const SuggestionsState();
    }
    final page = await ref.watch(friendDiscoveryProvider).suggestions();
    return SuggestionsState(items: page.items, nextCursor: page.nextCursor);
  }

  /// The next page, when there is one and none is on its way.
  Future<void> loadMore() async {
    final current = state.valueOrNull;
    if (current == null || !current.hasMore || current.loadingMore) return;
    state = AsyncData(current.copyWith(loadingMore: true));
    try {
      final page = await ref
          .read(friendDiscoveryProvider)
          .suggestions(cursor: current.nextCursor);
      final latest = state.valueOrNull ?? current;
      final known = {for (final c in latest.items) c.id};
      state = AsyncData(
        latest.copyWith(
          items: [
            ...latest.items,
            for (final c in page.items)
              if (!known.contains(c.id)) c,
          ],
          nextCursor: () => page.nextCursor,
          loadingMore: false,
        ),
      );
    } catch (error) {
      debugPrint('[friends] more suggestions failed: $error');
      final latest = state.valueOrNull ?? current;
      state = AsyncData(latest.copyWith(loadingMore: false));
    }
  }

  /// Sends [id] a request. The card stays, saying "Requested".
  Future<AddFriendResult> add(String id) async {
    _setRelation(id, PersonRelation.outgoing);
    try {
      final result = await ref.read(friendsRepositoryProvider).requestUser(id);
      switch (result) {
        case AddFriendResult.accepted:
          _setRelation(id, PersonRelation.friend);
        case AddFriendResult.notFound:
        case AddFriendResult.self:
          _remove(id);
        case AddFriendResult.sent:
        case AddFriendResult.already:
          break;
      }
      return result;
    } catch (_) {
      _setRelation(id, PersonRelation.none);
      rethrow;
    }
  }

  /// Takes [id] off the list and tells the server.
  Future<void> dismiss(String id) async {
    _remove(id);
    try {
      await ref.read(friendDiscoveryProvider).dismiss(id);
    } catch (error) {
      debugPrint('[friends] dismiss failed: $error');
    }
  }

  /// [id]'s card was on screen. Reported a couple of seconds later, together
  /// with the others, once per card.
  void markSeen(String id) {
    if (_reported.contains(id) || !_seen.add(id)) return;
    _flush ??= Timer(const Duration(seconds: 2), _report);
  }

  Future<void> _report() async {
    _flush = null;
    final batch = _seen.toList();
    _seen.clear();
    _reported.addAll(batch);
    try {
      await ref.read(friendDiscoveryProvider).seen(batch);
    } catch (error) {
      debugPrint('[friends] seen failed: $error');
    }
  }

  void _setRelation(String id, PersonRelation relation) {
    final current = state.valueOrNull;
    if (current == null) return;
    state = AsyncData(
      current.copyWith(
        items: [
          for (final c in current.items)
            c.id == id ? c.copyWith(relation: relation) : c,
        ],
      ),
    );
  }

  void _remove(String id) {
    final current = state.valueOrNull;
    if (current == null) return;
    state = AsyncData(
      current.copyWith(
        items: [
          for (final c in current.items)
            if (c.id != id) c,
        ],
      ),
    );
  }
}
