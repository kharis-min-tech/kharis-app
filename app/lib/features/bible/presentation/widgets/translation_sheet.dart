import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:kharis_app/features/home/data/bible_repository.dart';
import 'package:kharis_app/shared/providers/bible_provider.dart';
import 'package:kharis_app/ui/components/components.dart';

/// The translation switcher: a short sheet listing the approved translations
/// the account returns, the reading one marked. One tap switches (and
/// remembers) the translation and closes the sheet.
Future<void> showTranslationSheet(BuildContext context) =>
    showKBottomSheet<void>(
      context: context,
      title: 'Translation',
      builder: (_) => const TranslationSheet(),
    );

class TranslationSheet extends ConsumerStatefulWidget {
  const TranslationSheet({super.key});

  @override
  ConsumerState<TranslationSheet> createState() => _TranslationSheetState();
}

class _TranslationSheetState extends ConsumerState<TranslationSheet> {
  @override
  void initState() {
    super.initState();
    // Some versions were missing last time because their source did not
    // answer: ask again, showing the known ones meanwhile.
    if (!ref.read(bibleRepositoryProvider).versionsIncomplete) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.invalidate(biblesProvider);
    });
  }

  @override
  Widget build(BuildContext context) {
    final selected = ref.watch(selectedBibleProvider);

    return ref
        .watch(biblesProvider)
        .when(
          loading: () => const Column(
            key: Key('bible-versions-loading'),
            mainAxisSize: MainAxisSize.min,
            children: [
              KSkeleton(height: KSize.listRow, radius: KRadius.card),
              SizedBox(height: KSpace.md),
              KSkeleton(height: KSize.listRow, radius: KRadius.card),
            ],
          ),
          error: (_, _) => KErrorState(
            message:
                'The translations didn\u2019t load. '
                'Check your connection and retry.',
            onRetry: () => ref.invalidate(biblesProvider),
          ),
          data: (bibles) => SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, group) in {
                  for (final b in bibles) b.group,
                }.indexed) ...[
                  if (i > 0) const SizedBox(height: KSpace.x3),
                  if (bibles.any((b) => b.group != group)) ...[
                    Semantics(header: true, child: KOverline(group.label)),
                    const SizedBox(height: KSpace.md),
                  ],
                  KListGroup(
                    children: [
                      for (final b in bibles)
                        if (b.group == group)
                          _Translation(
                            key: Key('bible-version-${b.id}'),
                            bible: b,
                            selected: b.id == selected.id,
                            onTap: () => _choose(b),
                          ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        );
  }

  void _choose(BibleVersion bible) {
    unawaited(ref.read(selectedBibleProvider.notifier).select(bible));
    Navigator.of(context).pop();
  }
}

/// One translation: its abbreviation, its full name and a radio mark.
class _Translation extends StatelessWidget {
  const _Translation({
    super.key,
    required this.bible,
    required this.selected,
    required this.onTap,
  });

  final BibleVersion bible;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: selected,
      child: KListRow(
        title: bible.abbreviation,
        meta: bible.title.isEmpty ? null : bible.title,
        trailing: KRadioMark(selected: selected),
        onTap: onTap,
      ),
    );
  }
}
