import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:kharis_app/core/constants/app_links.dart';
import 'package:kharis_app/features/home/data/inbox_repository.dart';
import 'package:kharis_app/shared/network/api_error.dart';
import 'package:kharis_app/shared/providers/sermon_provider.dart';
import 'package:kharis_app/ui/components/components.dart';

import '../../data/nudges.dart';
import '../../providers/nudges_providers.dart';

/// Under a nudge in the inbox: go and read or listen, and a one-tap reply
/// (the friend sees it in their inbox, not as a phone notification).
class NudgeInboxActions extends ConsumerStatefulWidget {
  const NudgeInboxActions({super.key, required this.item});

  final InboxItem item;

  @override
  ConsumerState<NudgeInboxActions> createState() => _NudgeInboxActionsState();
}

class _NudgeInboxActionsState extends ConsumerState<NudgeInboxActions> {
  String? _replied;
  String? _sending;
  String? _error;

  Future<void> _reply(NudgeReply reply) async {
    final id = widget.item.payload['nudgeId'];
    if (id is! String) return;
    setState(() {
      _sending = reply.id;
      _error = null;
    });
    try {
      await ref.read(nudgeReplierProvider)(id, reply.id);
      if (mounted) setState(() => _replied = reply.text);
    } catch (error) {
      if (mounted) setState(() => _error = ApiError.describe(error));
    } finally {
      if (mounted) setState(() => _sending = null);
    }
  }

  void _go(String location) {
    Navigator.of(context).pop();
    context.go(location);
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final kind = NudgeKind.parse(widget.item.payload['kind']);
    final replies =
        ref.watch(nudgeOptionsProvider).valueOrNull?.replies ?? kNudgeReplies;
    final latest = ref.watch(latestSermonsProvider).firstOrNull;
    final replied = _replied;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (kind != NudgeKind.message)
          KButton(
            key: const Key('nudge-open-reading'),
            label: "Read today's passage",
            icon: KIcons.bookOpen,
            expand: true,
            onPressed: () => _go('/bible/reading'),
          ),
        if (kind == NudgeKind.both) const SizedBox(height: KSpace.md),
        if (kind != NudgeKind.reading)
          KButton(
            key: const Key('nudge-open-message'),
            label: 'Listen to the latest message',
            icon: KIcons.messages,
            variant: kind == NudgeKind.both
                ? KButtonVariant.tonal
                : KButtonVariant.primary,
            expand: true,
            onPressed: () => _go(
              latest == null
                  ? '/messages'
                  : '/${AppLinks.messageSegment}/${Uri.encodeComponent(latest.id)}',
            ),
          ),
        const SizedBox(height: KSpace.x3),
        if (replied != null)
          Text(
            'You replied: $replied',
            key: const Key('nudge-replied'),
            style: KharisText.caption.copyWith(color: k.muted),
          )
        else
          Wrap(
            spacing: KSpace.md,
            runSpacing: KSpace.md,
            children: [
              for (final reply in replies)
                KButton(
                  key: Key('nudge-reply-${reply.id}'),
                  label: reply.text,
                  variant: KButtonVariant.outline,
                  loading: _sending == reply.id,
                  onPressed: _sending == null
                      ? () => unawaited(_reply(reply))
                      : null,
                ),
            ],
          ),
        if (_error != null) ...[
          const SizedBox(height: KSpace.md),
          Text(
            _error!,
            key: const Key('nudge-reply-error'),
            style: KharisText.caption.copyWith(color: k.muted),
          ),
        ],
      ],
    );
  }
}
