import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:kharis_app/shared/providers/downloads_provider.dart';
import 'package:kharis_app/ui/components/components.dart';

import '../message_list.dart';

/// "820 KB", "48 MB", "1.2 GB".
String formatBytes(int bytes) {
  const kb = 1024;
  const mb = kb * 1024;
  const gb = mb * 1024;
  if (bytes >= gb) return '${(bytes / gb).toStringAsFixed(1)} GB';
  if (bytes >= mb) return '${(bytes / mb).round()} MB';
  return '${(bytes / kb).ceil()} KB';
}

/// The saved messages as slivers: a total line and a row for each, newest
/// saved first, each removable by a swipe or its remove button. Shows an
/// empty state when nothing is saved.
class DownloadsList extends ConsumerWidget {
  const DownloadsList({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final downloads = ref.watch(downloadsProvider);
    final repository = ref.read(downloadsRepositoryProvider);

    if (downloads.isEmpty) {
      return SliverToBoxAdapter(
        child: KEmptyState(
          key: const Key('downloads-empty'),
          icon: KIcons.download,
          title: 'No downloads yet',
          hint: 'Download a message to listen without a connection.',
          action: KButton(
            label: 'Browse messages',
            variant: KButtonVariant.outline,
            onPressed: () => context.go('/messages'),
          ),
        ),
      );
    }

    final total = downloads.fold<int>(0, (sum, d) => sum + d.bytes);
    final queue = [for (final d in downloads) d.sermon];
    final count = downloads.length == 1
        ? '1 message'
        : '${downloads.length} messages';

    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: KSpace.gutter),
      sliver: SliverMainAxisGroup(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(bottom: KSpace.x3),
              child: _StorageHero(
                count: count,
                total: total,
                sizes: [for (final d in downloads) d.bytes],
              ),
            ),
          ),
          KSliverListGroup(
            itemCount: downloads.length,
            itemBuilder: (context, i) {
              final d = downloads[i];
              void remove() => unawaited(repository.delete(d.sermon.id));
              return Dismissible(
                key: ValueKey('download-${d.sermon.id}'),
                direction: DismissDirection.endToStart,
                onDismissed: (_) => remove(),
                child: MessageRow(
                  sermon: d.sermon,
                  queue: queue,
                  trailingLabel: formatBytes(d.bytes),
                  trailing: KIconButton(
                    key: ValueKey('download-remove-${d.sermon.id}'),
                    icon: KIcons.close,
                    label: 'Remove download',
                    onPressed: remove,
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

/// `/downloads`: every saved message.
class DownloadsScreen extends StatelessWidget {
  const DownloadsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(
          slivers: [
            const SliverToBoxAdapter(child: KScreenHeader(title: 'Downloads')),
            const SliverToBoxAdapter(child: SizedBox(height: KSpace.lg)),
            const DownloadsList(),
            SliverPadding(
              padding: EdgeInsets.only(
                bottom:
                    KSize.contentBottomPad +
                    MediaQuery.paddingOf(context).bottom,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The top of Downloads, on ink: how many messages are ready offline, the
/// space they take, and a bar split into one piece per message.
class _StorageHero extends StatelessWidget {
  const _StorageHero({
    required this.count,
    required this.total,
    required this.sizes,
  });

  /// "3 messages".
  final String count;
  final int total;
  final List<int> sizes;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final faint = k.onInk.withValues(alpha: 0.72);
    final colours = [k.highlight, k.primary, k.highlightLight, k.onInk];

    return KInkPanel(
      key: const Key('downloads-total'),
      semanticLabel: '$count, ${formatBytes(total)} on this phone',
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: KSize.thumb,
                  height: KSize.thumb,
                  decoration: BoxDecoration(
                    color: k.onInk.withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: KIcon(KIcons.download, color: k.highlight),
                  ),
                ),
                const SizedBox(width: KSpace.xl),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'READY OFFLINE',
                        style: KharisText.small.copyWith(
                          color: k.highlightLight,
                        ),
                      ),
                      Text(
                        count,
                        style: KharisText.section.copyWith(color: k.onInk),
                      ),
                    ],
                  ),
                ),
                Text(
                  formatBytes(total),
                  style: KharisText.headline.copyWith(color: k.onInk),
                ),
              ],
            ),
            const SizedBox(height: KSpace.x3),
            ClipRRect(
              borderRadius: const BorderRadius.all(Radius.circular(4)),
              child: SizedBox(
                height: 8,
                child: Row(
                  children: [
                    for (final (i, bytes) in sizes.indexed) ...[
                      if (i > 0) const SizedBox(width: 2),
                      Expanded(
                        flex: (bytes / (total == 0 ? 1 : total) * 1000)
                            .round()
                            .clamp(1, 1000),
                        child: ColoredBox(
                          color: colours[i % colours.length].withValues(
                            alpha: i % colours.length == 3 ? 0.5 : 1,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: KSpace.sm),
            Text(
              'Listen anywhere, even without a connection.',
              style: KharisText.caption.copyWith(color: faint),
            ),
          ],
        ),
      ),
    );
  }
}
