import 'friend_models.dart';
import 'friends_api.dart';

/// Finding people to add: People You May Know, search and contacts.
abstract class FriendDiscovery {
  /// A page of suggestions; [cursor] is the last page's `nextCursor`.
  Future<CandidatePage> suggestions({String? cursor});

  /// Removes a suggestion. The first time it only leaves the list; from the
  /// second it stays away for 15 days.
  Future<void> dismiss(String userId);

  /// The suggestion cards that were on screen.
  Future<void> seen(List<String> userIds);

  /// Members whose name starts with [query], 10 at a time.
  Future<CandidatePage> search(String query, {String? cursor});

  /// Sends the phone's contacts and answers with the members among them.
  Future<List<FriendCandidate>> syncContacts({
    required List<String> phones,
    required List<String> emails,
  });

  /// Members from the last contacts sync.
  Future<List<FriendCandidate>> contactMatches();

  /// Contacts access was turned off: the server forgets them.
  Future<void> forgetContacts();
}

/// [FriendDiscovery] on the Kharis API.
class ApiFriendDiscovery implements FriendDiscovery {
  ApiFriendDiscovery(this._api);

  final FriendsApi _api;

  static CandidatePage _page(Object? data) {
    if (data is! Map) return CandidatePage.empty;
    return CandidatePage([
      for (final raw in (data['items'] as List? ?? const []))
        ?FriendCandidate.fromApi(raw),
    ], data['nextCursor'] as String?);
  }

  @override
  Future<CandidatePage> suggestions({String? cursor}) async =>
      _page(FriendsApi.data(await _api.suggestions(cursor: cursor)));

  @override
  Future<void> dismiss(String userId) => _api.dismissSuggestion(userId);

  @override
  Future<void> seen(List<String> userIds) =>
      userIds.isEmpty ? Future.value() : _api.suggestionsSeen(userIds);

  @override
  Future<CandidatePage> search(String query, {String? cursor}) async =>
      _page(FriendsApi.data(await _api.search(query, cursor: cursor)));

  @override
  Future<List<FriendCandidate>> syncContacts({
    required List<String> phones,
    required List<String> emails,
  }) async => _page(
    FriendsApi.data(await _api.syncContacts(phones: phones, emails: emails)),
  ).items;

  @override
  Future<List<FriendCandidate>> contactMatches() async =>
      _page(FriendsApi.data(await _api.contacts())).items;

  @override
  Future<void> forgetContacts() => _api.forgetContacts();
}

/// Sample people for debug builds until the friends backend is live. Every
/// name ends in "Sample", and screens label them as sample data.
class SampleFriendDiscovery implements FriendDiscovery {
  SampleFriendDiscovery(this.people);

  /// Everyone who can be suggested, searched or matched.
  final List<FriendCandidate> people;
  final Set<String> _dismissed = {};

  @override
  Future<CandidatePage> suggestions({String? cursor}) async {
    final start = int.tryParse(cursor ?? '') ?? 0;
    final left = [
      for (final p in people)
        if (!_dismissed.contains(p.id)) p,
    ];
    final page = left.skip(start).take(10).toList();
    final next = start + page.length;
    return CandidatePage(page, next < left.length ? '$next' : null);
  }

  @override
  Future<void> dismiss(String userId) async => _dismissed.add(userId);

  @override
  Future<void> seen(List<String> userIds) async {}

  @override
  Future<CandidatePage> search(String query, {String? cursor}) async {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return CandidatePage.empty;
    final found = [
      for (final p in people)
        if (p.name.toLowerCase().split(' ').any((w) => w.startsWith(q)) ||
            p.name.toLowerCase().startsWith(q))
          p.copyWith(relation: PersonRelation.none),
    ];
    return CandidatePage(found.take(10).toList(), null);
  }

  @override
  Future<List<FriendCandidate>> syncContacts({
    required List<String> phones,
    required List<String> emails,
  }) => contactMatches();

  @override
  Future<List<FriendCandidate>> contactMatches() async => [
    for (final p in people)
      if (p.reason == SuggestionReason.contacts) p,
  ];

  @override
  Future<void> forgetContacts() async {}
}
