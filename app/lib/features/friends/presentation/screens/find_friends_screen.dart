import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:kharis_app/shared/network/api_error.dart';
import 'package:kharis_app/ui/components/components.dart';

import '../../data/device_contacts.dart';
import '../../data/friend_models.dart';
import '../../providers/friends_providers.dart';
import '../../providers/friends_sync.dart';
import '../friend_routes.dart';
import '../widgets/add_friend_sheet.dart';
import '../widgets/sample_data_banner.dart';
import '../widgets/suggested_for_you.dart';

/// Find friends (`/friends/find`): search members by name, people from the
/// phone's contacts, People You May Know, and adding by code or inviting
/// someone to Kharis.
class FindFriendsScreen extends ConsumerStatefulWidget {
  const FindFriendsScreen({super.key});

  @override
  ConsumerState<FindFriendsScreen> createState() => _FindFriendsScreenState();
}

class _FindFriendsScreenState extends ConsumerState<FindFriendsScreen> {
  final _query = TextEditingController();
  final _scroll = ScrollController();
  Timer? _debounce;

  /// The search shown, and what is loaded of it.
  String _shown = '';
  List<FriendCandidate> _results = const [];
  String? _next;
  bool _searching = false;
  bool _loadingMore = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onChanged(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () => _search(text));
  }

  Future<void> _search(String text) async {
    final q = text.trim();
    if (q == _shown && _error == null) return;
    setState(() {
      _shown = q;
      _error = null;
      _searching = q.isNotEmpty;
      if (q.isEmpty) {
        _results = const [];
        _next = null;
      }
    });
    if (q.isEmpty) return;
    try {
      final page = await ref.read(friendDiscoveryProvider).search(q);
      if (!mounted || q != _shown) return;
      setState(() {
        _results = page.items;
        _next = page.nextCursor;
        _searching = false;
      });
    } catch (error) {
      if (!mounted || q != _shown) return;
      setState(() {
        _searching = false;
        _error = ApiError.describe(error);
      });
    }
  }

  void _onScroll() {
    if (_scroll.position.extentAfter < 400) unawaited(_loadMore());
  }

  Future<void> _loadMore() async {
    final cursor = _next;
    final q = _shown;
    if (cursor == null || _loadingMore || q.isEmpty) return;
    setState(() => _loadingMore = true);
    try {
      final page = await ref
          .read(friendDiscoveryProvider)
          .search(q, cursor: cursor);
      if (!mounted || q != _shown) return;
      final known = {for (final r in _results) r.id};
      setState(() {
        _results = [
          ..._results,
          for (final r in page.items)
            if (!known.contains(r.id)) r,
        ];
        _next = page.nextCursor;
      });
    } catch (_) {
      // The next scroll tries again.
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _add(FriendCandidate person) async {
    void mark(PersonRelation relation) => setState(() {
      _results = [
        for (final r in _results)
          r.id == person.id ? r.copyWith(relation: relation) : r,
      ];
    });
    mark(PersonRelation.outgoing);
    try {
      final result = await ref
          .read(friendsRepositoryProvider)
          .requestUser(person.id);
      if (!mounted) return;
      if (result == AddFriendResult.accepted) mark(PersonRelation.friend);
    } catch (error) {
      if (!mounted) return;
      mark(PersonRelation.none);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ApiError.describe(error)),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final searching = _shown.isNotEmpty;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: KSize.maxContentWidth),
            child: ListView(
              controller: _scroll,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.only(
                top: KSpace.md,
                bottom: KSize.contentBottomPad,
              ),
              children: [
                const KScreenHeader(title: 'Find friends'),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: KSpace.gutter,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SampleDataBanner(
                        padding: EdgeInsets.only(bottom: KSpace.x3),
                      ),
                      KSearchField(
                        key: const Key('find-friends-search'),
                        hint: 'Search by name',
                        controller: _query,
                        onChanged: _onChanged,
                        onSubmitted: _search,
                      ),
                      if (searching) ...[
                        const SizedBox(height: KSpace.x3),
                        if (_searching)
                          const Center(
                            child: Padding(
                              padding: EdgeInsets.all(KSpace.x3),
                              child: CircularProgressIndicator(),
                            ),
                          )
                        else if (_error != null)
                          Text(
                            _error!,
                            key: const Key('find-friends-error'),
                            style: KharisText.body.copyWith(color: k.muted),
                          )
                        else if (_results.isEmpty)
                          Text(
                            'No one called "$_shown" can be found. They may '
                            'have chosen not to be findable: ask them for '
                            'their code.',
                            key: const Key('find-friends-none'),
                            style: KharisText.body.copyWith(color: k.muted),
                          )
                        else
                          KListGroup(
                            key: const Key('find-friends-results'),
                            children: [
                              for (final person in _results)
                                CandidateRow(
                                  key: Key('find-friends-row-${person.id}'),
                                  person: person,
                                  meta: person.branch,
                                  onAdd: () => _add(person),
                                ),
                            ],
                          ),
                        if (_loadingMore)
                          const Padding(
                            padding: EdgeInsets.all(KSpace.x3),
                            child: Center(child: CircularProgressIndicator()),
                          ),
                      ],
                    ],
                  ),
                ),
                if (!searching) ...[
                  const SizedBox(height: KSpace.section),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: KSpace.gutter),
                    child: _FromContacts(),
                  ),
                  const SizedBox(height: KSpace.section),
                  const SuggestedForYou(showSeeAll: false),
                  const SizedBox(height: KSpace.section),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: KSpace.gutter,
                    ),
                    child: KListGroup(
                      children: [
                        KListRow(
                          key: const Key('find-friends-code'),
                          title: 'Add by code',
                          meta: 'Type the code a friend gave you',
                          leading: const KIcon(KIcons.plus),
                          showChevron: true,
                          onTap: () => unawaited(showAddFriendSheet(context)),
                        ),
                        KListRow(
                          key: const Key('find-friends-invite'),
                          title: 'Invite to Kharis',
                          meta: 'By text, WhatsApp or any app',
                          leading: const KIcon(KIcons.share),
                          showChevron: true,
                          onTap: () => unawaited(
                            ref.read(friendInviteShareProvider)(
                              friendInviteText(
                                ref.read(friendsRepositoryProvider).myCode,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "From your contacts": a button that asks for access, then the members
/// among the phone's contacts.
class _FromContacts extends ConsumerWidget {
  const _FromContacts();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final k = context.k;
    final async = ref.watch(contactFriendsProvider);
    final state = async.valueOrNull;
    final notifier = ref.read(contactFriendsProvider.notifier);

    Widget body;
    if (state == null) {
      body = async.hasError
          ? Text(
              ApiError.describe(async.error!),
              style: KharisText.body.copyWith(color: k.muted),
            )
          : const KSkeleton(height: 72);
    } else if (state.access != ContactsAccess.granted) {
      body = KCard(
        key: const Key('find-friends-contacts-connect'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'See which of your contacts are on Kharis.',
              style: KharisText.itemTitle.copyWith(color: k.text),
            ),
            const SizedBox(height: KSpace.xs),
            Text(
              state.access == ContactsAccess.blocked
                  ? 'Contacts access is off for Kharis. Turn it on in '
                        'Settings to find friends.'
                  : 'Only members who can be found are shown. Your contacts '
                        'are never shown to anyone.',
              style: KharisText.meta.copyWith(color: k.muted),
            ),
            const SizedBox(height: KSpace.md),
            KButton(
              key: const Key('find-friends-contacts-allow'),
              label: state.access == ContactsAccess.blocked
                  ? 'Open Settings'
                  : 'Find friends from contacts',
              icon: KIcons.users,
              variant: KButtonVariant.tonal,
              expand: true,
              onPressed: () => unawaited(notifier.connect()),
            ),
          ],
        ),
      );
    } else if (state.syncing) {
      body = const KSkeleton(height: 72);
    } else if (state.matches.isEmpty) {
      body = Text(
        'None of your contacts are on Kharis yet. Invite them below.',
        key: const Key('find-friends-contacts-none'),
        style: KharisText.body.copyWith(color: k.muted),
      );
    } else {
      body = KListGroup(
        key: const Key('find-friends-contacts'),
        children: [
          for (final person in state.matches)
            CandidateRow(
              key: Key('find-friends-contact-${person.id}'),
              person: person,
              meta: 'In your contacts',
              onAdd: () => unawaited(notifier.add(person.id)),
            ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const KSectionHeader(title: 'From your contacts'),
        body,
      ],
    );
  }
}

/// Someone the member could add: photo, name, [meta], and Add (or where
/// things stand).
class CandidateRow extends StatelessWidget {
  const CandidateRow({
    super.key,
    required this.person,
    required this.onAdd,
    this.meta,
  });

  final FriendCandidate person;
  final String? meta;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return KListRow(
      title: person.name,
      meta: meta,
      leading: KAvatar(initial: person.initial, imageUrl: person.imageUrl),
      trailing: switch (person.relation) {
        PersonRelation.none => KButton(
          key: Key('candidate-add-${person.id}'),
          label: 'Add',
          variant: KButtonVariant.tonal,
          onPressed: onAdd,
        ),
        PersonRelation.incoming => KButton(
          key: Key('candidate-accept-${person.id}'),
          label: 'Accept',
          variant: KButtonVariant.tonal,
          onPressed: onAdd,
        ),
        PersonRelation.outgoing => Text(
          'Requested',
          key: Key('candidate-requested-${person.id}'),
          style: KharisText.meta.copyWith(color: context.k.muted),
        ),
        PersonRelation.friend => Text(
          'Friends',
          key: Key('candidate-friends-${person.id}'),
          style: KharisText.meta.copyWith(color: context.k.muted),
        ),
      },
    );
  }
}
