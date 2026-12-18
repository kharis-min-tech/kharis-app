import 'package:flutter/widgets.dart';

import '../../theme/kharis_theme.dart';
import 'k_icon.dart';
import 'k_icon_button.dart';
import 'k_layout.dart';

/// The header of a screen: the screen title on the left and up to two
/// [KIconButton]s on the right.
///
/// A screen opened on top of another gets a Back arrow at the top left,
/// above the title, as well as swipe back and the system back. Like
/// Flutter's AppBar, the header works that out from its route and pops it;
/// [onBack] replaces the pop, and [showBack] turns the arrow off or forces
/// it on. A tab's own screen has nothing underneath, so it has no arrow.
///
/// At large text sizes the actions move to their own row above the title, so
/// the title has the full width and is not broken mid-word.
class KScreenHeader extends StatelessWidget {
  const KScreenHeader({
    super.key,
    required this.title,
    this.actions = const [],
    this.onBack,
    this.showBack,
  });

  final String title;

  /// Up to two [KIconButton]s.
  final List<Widget> actions;

  /// What Back does. Null pops this screen.
  final VoidCallback? onBack;

  /// Whether to show Back. Null shows it when this screen can be popped.
  final bool? showBack;

  @override
  Widget build(BuildContext context) {
    assert(actions.length <= 2, 'A screen header holds two actions at most.');

    final heading = Semantics(
      header: true,
      child: _FittedTitle(title, color: context.k.text),
    );
    final back = showBack ?? (onBack != null || KBackButton.canGoBack(context));
    final buttons = [
      for (final (i, action) in actions.indexed) ...[
        if (i > 0) const SizedBox(width: KSpace.md),
        action,
      ],
    ];

    final header = Padding(
      padding: const EdgeInsets.symmetric(horizontal: KSpace.gutter),
      child: actions.isNotEmpty && kIsLargeText(context)
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: buttons,
                ),
                heading,
              ],
            )
          // At least a touch target tall, whatever the actions: the title
          // then sits at the same height on every tab (Messages' icons,
          // Bible's version picker, none on Give and More), so it does not
          // jump as tabs change.
          : ConstrainedBox(
              constraints: const BoxConstraints(minHeight: KSize.touchMin),
              child: Row(
                children: [
                  Expanded(child: heading),
                  if (buttons.isNotEmpty) const SizedBox(width: KSpace.md),
                  ...buttons,
                ],
              ),
            ),
    );
    if (!back) return header;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          // The arrow's glyph lines up with the title; its touch area spills
          // into the gutter.
          padding: const EdgeInsetsDirectional.only(
            start: KSpace.gutter - (KSize.touchMin - KSize.icon) / 2,
          ),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: KBackButton(onPressed: onBack),
          ),
        ),
        header,
      ],
    );
  }
}

/// A screen title shown in full: the screen title size when it fits on two
/// lines, otherwise the smaller sub-page title size on as many lines as it
/// needs. A long collection name ("Within The Veil And Outside The Camp – Dr
/// David Antwi") used to end in "…", hiding which collection was open.
class _FittedTitle extends StatelessWidget {
  const _FittedTitle(this.title, {required this.color});

  final String title;
  final Color color;

  static const int _largeMaxLines = 2;

  @override
  Widget build(BuildContext context) {
    final large = KharisText.screenTitle.copyWith(color: color);
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(text: title, style: large),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: _largeMaxLines,
        )..layout(maxWidth: constraints.maxWidth);
        final fits = !painter.didExceedMaxLines;
        painter.dispose();
        return Text(
          title,
          style: fits ? large : KharisText.pageTitle.copyWith(color: color),
        );
      },
    );
  }
}

/// The Back arrow screens show at their top left. Null [onPressed] pops the
/// screen it is on.
class KBackButton extends StatelessWidget {
  const KBackButton({super.key, this.onPressed});

  final VoidCallback? onPressed;

  /// Whether the screen around [context] has one underneath to go back to.
  static bool canGoBack(BuildContext context) =>
      ModalRoute.of(context)?.impliesAppBarDismissal ?? false;

  @override
  Widget build(BuildContext context) {
    return KIconButton(
      key: const Key('screen-back'),
      icon: KIcons.back,
      label: 'Back',
      onPressed: onPressed ?? () => Navigator.maybePop(context),
    );
  }
}
