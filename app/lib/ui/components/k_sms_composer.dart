import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/kharis_theme.dart';
import 'k_amount_picker.dart';
import 'k_icon.dart';

/// A text message to compose before sending: who it goes to, then the
/// message as a bubble ("KCGIVE 5") whose amount can be typed in place or
/// stepped with − and +, a helper line, and quick amounts as chips.
///
/// The bubble is the Lucide message-square shape filled in, so it echoes
/// the chat icon of the tab that shows it: corners of [KRadius.button] (the
/// icon's own 2-in-14 ratio at this height) and a tail out of the
/// bottom-left corner.
///
/// The text is owned by the caller ([amountText], [onAmountTextChanged]);
/// [error] turns the bubble and the helper line to the error colour.
class KSmsComposer extends StatefulWidget {
  const KSmsComposer({
    super.key,
    required this.to,
    required this.keyword,
    required this.amountText,
    required this.onAmountTextChanged,
    required this.onLess,
    required this.onMore,
    required this.helper,
    required this.quickLabels,
    required this.selectedQuick,
    required this.onQuick,
    this.error = false,
    this.amountLabel = 'Amount in pounds',
    this.maxDigits = 2,
  });

  /// The number the text goes to, e.g. "70085".
  final String to;

  /// The message's first word, e.g. "KCGIVE".
  final String keyword;
  final String amountText;
  final ValueChanged<String> onAmountTextChanged;

  /// Null disables − or + (at the limit).
  final VoidCallback? onLess;
  final VoidCallback? onMore;

  /// Under the bubble: the limits, or what is wrong.
  final String helper;
  final List<String> quickLabels;

  /// Index into [quickLabels]; -1 for none.
  final int selectedQuick;
  final ValueChanged<int> onQuick;
  final bool error;

  /// Read by screen readers for the amount field.
  final String amountLabel;
  final int maxDigits;

  @override
  State<KSmsComposer> createState() => _KSmsComposerState();
}

/// The amount field's caret, and the room Flutter keeps for it after the
/// text (the caret plus a 1px gap).
const double _cursorWidth = 2;
const double _caretRoom = _cursorWidth + 1;

class _KSmsComposerState extends State<KSmsComposer>
    with WidgetsBindingObserver {
  final FocusNode _focus = FocusNode();

  /// The keyboard's height last time the window changed.
  double _keyboard = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  // Closing the keyboard with back or a swipe leaves a text field focused
  // (its cursor still blinking, ready to type) on Android. When the
  // keyboard goes away by any route, let the field go too.
  @override
  void didChangeMetrics() {
    final view = View.of(context);
    final keyboard = view.viewInsets.bottom / view.devicePixelRatio;
    if (_keyboard > 0 && keyboard == 0 && _focus.hasFocus) _focus.unfocus();
    _keyboard = keyboard;
  }

  late final TextEditingController _controller = TextEditingController(
    text: widget.amountText,
  );

  @override
  void didUpdateWidget(KSmsComposer old) {
    super.didUpdateWidget(old);
    // − , + and the chips change the amount from outside: show it.
    if (widget.amountText != _controller.text) {
      _controller.value = TextEditingValue(
        text: widget.amountText,
        selection: TextSelection.collapsed(offset: widget.amountText.length),
      );
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final fill = widget.error ? k.error : k.inverse;
    final ink = widget.error ? k.onError : k.onInverse;
    final style = KharisText.section.copyWith(color: ink);
    final scaler = MediaQuery.textScalerOf(context);
    final digitWidth = (TextPainter(
      text: TextSpan(text: '0' * widget.maxDigits, style: style),
      textDirection: Directionality.of(context),
      textScaler: scaler,
    )..layout()).width;

    final bubble = CustomPaint(
      painter: _BubbleTail(color: fill),
      child: Padding(
        // Room under the body for the tail.
        padding: const EdgeInsets.only(bottom: KSpace.xxl),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: fill,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(KRadius.button),
              topRight: Radius.circular(KRadius.button),
              bottomRight: Radius.circular(KRadius.button),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              KSpace.x3,
              KSpace.lg,
              KSpace.lg,
              KSpace.lg,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(widget.keyword, style: style),
                const SizedBox(width: KSpace.md),
                SizedBox(
                  width: digitWidth + KSpace.xl * 2,
                  child: TextField(
                    key: const Key('sms-amount-field'),
                    controller: _controller,
                    focusNode: _focus,
                    // A tap anywhere else ends the typing.
                    onTapOutside: (_) => _focus.unfocus(),
                    onChanged: widget.onAmountTextChanged,
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.done,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(widget.maxDigits),
                    ],
                    style: style.copyWith(color: fill),
                    cursorColor: fill,
                    cursorWidth: _cursorWidth,
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: ink,
                      // A text field keeps room for the caret on the right
                      // (cursor width 2 + a 1px gap), which pulls centred
                      // text left; the same on the left centres it.
                      contentPadding: const EdgeInsets.fromLTRB(
                        KSpace.sm + _caretRoom,
                        KSpace.xxs,
                        KSpace.sm,
                        KSpace.xxs,
                      ),
                      border: const OutlineInputBorder(
                        borderRadius: BorderRadius.all(
                          Radius.circular(KRadius.chip),
                        ),
                        borderSide: BorderSide.none,
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: const BorderRadius.all(
                          Radius.circular(KRadius.chip),
                        ),
                        borderSide: BorderSide(
                          color: k.focus,
                          width: KSize.outline,
                        ),
                      ),
                      semanticCounterText: '',
                      labelText: null,
                      hintText: null,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        MergeSemantics(
          child: Container(
            padding: const EdgeInsets.only(bottom: KSpace.xl),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: k.line)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text('To', style: KharisText.meta.copyWith(color: k.muted)),
                const SizedBox(width: KSpace.md),
                Text(
                  widget.to,
                  style: KharisText.itemTitle.copyWith(color: k.text),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: KSpace.x3),
        LayoutBuilder(
          builder: (context, constraints) {
            final less = KStepButton(
              key: const Key('sms-less'),
              icon: KLucide.minus,
              label: '£1 less',
              onPressed: widget.onLess,
              size: KSize.touchMin,
            );
            final more = KStepButton(
              key: const Key('sms-more'),
              icon: KLucide.plus,
              label: '£1 more',
              onPressed: widget.onMore,
              size: KSize.touchMin,
            );
            final message = Semantics(
              label: widget.amountLabel,
              child: Center(child: bubble),
            );
            // Nothing shrinks to fit: when the message is too wide for the
            // row (large text), it sits above the − and + instead.
            final keywordWidth = (TextPainter(
              text: TextSpan(text: widget.keyword, style: style),
              textDirection: Directionality.of(context),
              textScaler: scaler,
            )..layout()).width;
            final bubbleWidth =
                KSpace.x3 +
                keywordWidth +
                KSpace.md +
                digitWidth +
                KSpace.xl * 2 +
                KSpace.lg;
            const buttons = KSize.touchMin * 2 + KSpace.xl * 2;
            if (bubbleWidth <= constraints.maxWidth - buttons) {
              return Row(
                children: [
                  less,
                  const SizedBox(width: KSpace.xl),
                  Expanded(child: message),
                  const SizedBox(width: KSpace.xl),
                  more,
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                message,
                const SizedBox(height: KSpace.md),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    less,
                    const SizedBox(width: KSpace.x3),
                    more,
                  ],
                ),
              ],
            );
          },
        ),
        const SizedBox(height: KSpace.sm),
        Semantics(
          liveRegion: true,
          child: Text(
            KharisText.noOrphan(widget.helper),
            key: const Key('sms-helper'),
            textAlign: TextAlign.center,
            style: KharisText.caption.copyWith(
              color: widget.error ? k.error : k.muted,
            ),
          ),
        ),
        const SizedBox(height: KSpace.xxl),
        KAmountChips(
          labels: widget.quickLabels,
          keys: [for (final l in widget.quickLabels) Key('sms-$l')],
          selected: widget.selectedQuick,
          onSelected: widget.onQuick,
        ),
      ],
    );
  }
}

/// The tail out of the bubble's bottom-left corner: the Lucide
/// message-square's, a right triangle as deep as it is wide.
class _BubbleTail extends CustomPainter {
  const _BubbleTail({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const tail = KSpace.xxl;
    final top = size.height - tail;
    final path = Path()
      ..moveTo(0, top)
      ..lineTo(tail, top)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_BubbleTail old) => old.color != color;
}
