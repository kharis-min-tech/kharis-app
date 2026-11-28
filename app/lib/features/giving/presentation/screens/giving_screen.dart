import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:kharis_app/features/giving/data/giving_pages.dart';
import 'package:kharis_app/shared/models/campus_config.dart';
import 'package:kharis_app/shared/providers/branch_provider.dart';
import 'package:kharis_app/shared/providers/campus_config_provider.dart';
import 'package:kharis_app/ui/components/components.dart';

/// The bank-transfer rows of [giving], in display order. The card renders
/// these rows and "Copy bank details" copies the same rows, so what the
/// member sees is what lands on the clipboard.
List<(String, String)> givingBankRows(GivingDetails giving) => [
  if (giving.bankName case final v?) ('Bank', v),
  if (giving.accountName case final v?) ('Account name', v),
  if (giving.accountNumber case final v?) ('Account number', v),
  if (giving.sortCode case final v?) ('Sort code', v),
  if (giving.swiftBic case final v?) ('SWIFT/BIC', v),
  if (giving.iban case final v?) ('IBAN', v),
  if (giving.reference case final v?) ('Reference', v),
];

/// Clipboard text for [givingBankRows], one `Label: value` per line.
String givingClipboardText(GivingDetails giving) =>
    _rowsText(givingBankRows(giving));

String _rowsText(List<(String, String)> rows) =>
    rows.map((r) => '${r.$1}: ${r.$2}').join('\n');

// Every amount on Give is an int of pence (150 is £1.50): exact, with no
// floating-point rounding, and what Tithe.ly's link takes.

/// Quick amounts under the figure: £10, £25, £50, £100.
const List<int> kGiveQuickAmounts = [1000, 2500, 5000, 10000];

/// The amount Give opens on: £50.
const int kGiveDefaultAmount = 5000;

/// The smallest gift the app fills in: £1.
const int kGiveMinAmount = 100;

/// The largest gift the app fills in: £100,000. More is typed on the form.
const int kGiveMaxAmount = 10000000;

/// [text] typed as pounds ("120", "1.5", "1.50", "£1,250") in pence, or null
/// when it is not an amount of money.
int? parsePence(String text) {
  final m = RegExp(
    r'^\s*£?\s*(\d+)(?:\.(\d{0,2}))?\s*$',
  ).firstMatch(text.replaceAll(',', ''));
  if (m == null) return null;
  final pounds = int.parse(m.group(1)!);
  final pence = (m.group(2) ?? '').padRight(2, '0');
  return pounds * 100 + int.parse(pence);
}

/// Under the Give button when the gift is made on the branch's Tithe.ly form.
const String kGiveEncryptedNote =
    'Encrypted payment. Your receipt goes to your email.';

/// Under the Give button when the gift is made on kharis.org.
const String kGiveSecureNote =
    'You give securely on kharis.org, inside the app.';

/// What Kharis receives from [pence]: with Gift Aid, 25p more per £1,
/// rounded down to the penny so it never promises more than is claimed.
/// "£62.50" for £50, "£1.87" for £1.50.
String giveTotalLabel(int pence, {required bool giftAid}) =>
    kMoney(giftAid ? pence + pence ~/ 4 : pence);

/// What the member still chooses on the Tithe.ly form, which no link can
/// fill in: a repeating gift's frequency, and Gift Aid. Null when nothing.
String? giveNextPageHint(GivingFrequency frequency, {required bool giftAid}) {
  final repeat = frequency == GivingFrequency.oneOff ? null : frequency.label;
  return switch ((repeat, giftAid)) {
    (null, false) => null,
    (null, true) => 'On the next page, choose Yes to Claim Gift Aid.',
    (final r?, false) => 'On the next page, choose $r.',
    (final r?, true) =>
      'On the next page, choose $r, and Yes to Claim Gift Aid.',
  };
}

/// Give (`/give`).
///
/// For a branch that gives through Tithe.ly (almost every branch on
/// kharis.org/giving): the fund, the amount, how often, and Gift Aid, then
/// one button that opens the branch's own Tithe.ly form in the in-app browser
/// with the fund and amount already filled in (see [GivingPage.giveUri]).
///
/// For a branch with another giving page, or no branch yet: one button that
/// opens that page, or the kharis.org/giving branch list. The church-wide
/// bank-transfer details ([kBuiltInGiving]) sit below either way.
class GivingScreen extends ConsumerStatefulWidget {
  const GivingScreen({super.key});

  @override
  ConsumerState<GivingScreen> createState() => _GivingScreenState();
}

class _GivingScreenState extends ConsumerState<GivingScreen> {
  GivingFund _fund = GivingFund.tithe;
  int _amount = kGiveDefaultAmount;
  GivingFrequency _frequency = GivingFrequency.oneOff;
  bool _giftAid = true;

  Future<void> _open(Uri uri) async {
    final messenger = ScaffoldMessenger.of(context);
    final opened = await launchUrl(
      uri,
      // The giving page opens inside the app, never in another one. An
      // in-app browser tab (not a web view) keeps Apple Pay and Google Pay
      // working on the form.
      mode: LaunchMode.inAppBrowserView,
    ).catchError((Object _) => false);
    if (opened) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('Could not open ${uri.host}. Please try again.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  Future<void> _typeAmount() async {
    final typed = await showKBottomSheet<int>(
      context: context,
      title: 'Other amount',
      builder: (_) => _AmountSheet(initial: _amount),
    );
    if (typed != null && mounted) setState(() => _amount = typed);
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    const giving = kBuiltInGiving;
    final rows = givingBankRows(giving);
    final note = giving.note;
    final branch = ref.watch(currentBranchProvider).valueOrNull;
    final campus = ref.watch(currentCampusProvider);
    final recipient = branch ?? kChurchWideRecipient;
    final page = branch == null
        ? null
        : givingPageFor(
            slug: campus?.id,
            name: branch,
            studioLink: campus?.giving?.url,
            generalPage: kGivingUrl,
          );

    return Scaffold(
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: KSize.maxContentWidth),
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(
                top: KSpace.md,
                bottom: KSize.contentBottomPad,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const KScreenHeader(title: 'Give'),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      KSpace.gutter,
                      KSpace.sm,
                      KSpace.gutter,
                      0,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'To $recipient. Thank you for giving.',
                          style: KharisText.body.copyWith(color: k.muted),
                        ),
                        const SizedBox(height: KSpace.xxl),
                        const _ScriptureCard(),
                        if (page != null && page.canPrefill)
                          ..._form(page)
                        else ...[
                          const SizedBox(height: KSpace.x3),
                          KButton(
                            key: const Key('give-button'),
                            label: 'Give to $recipient',
                            size: KButtonSize.cta,
                            expand: true,
                            onPressed: () => _open(
                              page?.giveUri() ?? Uri.parse(kGivingUrl),
                            ),
                          ),
                          const SizedBox(height: KSpace.md),
                          const _SecureNote(kGiveSecureNote),
                        ],
                        if (rows.isNotEmpty) ...[
                          const SizedBox(height: KSpace.section),
                          _BankTransferCard(
                            rows: rows,
                            recipient: kChurchWideRecipient,
                          ),
                        ],
                        if (note != null) ...[
                          const SizedBox(height: KSpace.xl),
                          Text(
                            note,
                            key: const ValueKey('giving-note'),
                            style: KharisText.meta.copyWith(color: k.muted),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Fund, amount, frequency, Gift Aid and the Give button, for a branch
  /// with a Tithe.ly form.
  List<Widget> _form(GivingPage page) {
    final k = context.k;
    final hint = giveNextPageHint(_frequency, giftAid: _giftAid);
    return [
      const SizedBox(height: KSpace.lg + KSpace.md),
      Semantics(
        container: true,
        label: 'Choose where to give',
        explicitChildNodes: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, fund) in GivingFund.values.indexed) ...[
              if (i > 0) const SizedBox(height: KSpace.md),
              KOptionCard(
                key: Key('give-fund-${fund.name}'),
                title: fund.label,
                meta: fund.meta,
                icon: _fundIcon(fund),
                selected: fund == _fund,
                onTap: () => setState(() => _fund = fund),
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: KSpace.x3),
      KCard(
        padding: const EdgeInsets.all(KSpace.x3 + KSpace.xxs),
        child: KAmountPicker(
          amount: _amount,
          caption: '${_fund.label} · ${_frequency.caption}',
          quickAmounts: kGiveQuickAmounts,
          min: kGiveMinAmount,
          max: kGiveMaxAmount,
          onChanged: (v) => setState(() => _amount = v),
          onEdit: _typeAmount,
        ),
      ),
      const SizedBox(height: KSpace.xxl),
      KSegmentedControl(
        segments: [
          for (final f in GivingFrequency.values)
            KSegment(
              key: Key('give-frequency-${f.name}'),
              label: f.label,
              semanticLabel: f.label,
              selected: f == _frequency,
              onTap: f == _frequency
                  ? null
                  : () => setState(() => _frequency = f),
            ),
        ],
      ),
      const SizedBox(height: KSpace.xxl),
      _GiftAidCard(
        giftAid: _giftAid,
        onChanged: (v) => setState(() => _giftAid = v),
      ),
      const SizedBox(height: KSpace.lg + KSpace.md),
      MergeSemantics(
        child: Row(
          key: const Key('give-total'),
          children: [
            Expanded(
              child: Text(
                _giftAid ? 'With Gift Aid, Kharis receives' : 'Kharis receives',
                style: KharisText.meta.copyWith(color: k.muted),
              ),
            ),
            const SizedBox(width: KSpace.md),
            Text(
              giveTotalLabel(_amount, giftAid: _giftAid),
              style: KharisText.itemTitle.copyWith(color: k.text),
            ),
          ],
        ),
      ),
      const SizedBox(height: KSpace.lg),
      KButton(
        key: const Key('give-button'),
        label: 'Give ${kMoney(_amount)} ${_frequency.buttonSuffix}',
        size: KButtonSize.cta,
        expand: true,
        onPressed: () => _open(
          page.giveUri(
            fund: _fund,
            amountPence: _amount,
            frequency: _frequency,
          ),
        ),
      ),
      if (hint != null) ...[
        const SizedBox(height: KSpace.md),
        Text(
          hint,
          key: const Key('give-next-page-hint'),
          textAlign: TextAlign.center,
          style: KharisText.caption.copyWith(color: k.text),
        ),
      ],
      const SizedBox(height: KSpace.lg),
      const _SecureNote(kGiveEncryptedNote),
    ];
  }
}

String _fundIcon(GivingFund fund) => switch (fund) {
  GivingFund.tithe => KIcons.gift,
  GivingFund.offering => KIcons.heart,
  GivingFund.seedFaith => KIcons.sparkle,
  GivingFund.altarOfSacrifice => KIcons.flame,
};

/// The lock and one line under the Give button.
class _SecureNote extends StatelessWidget {
  const _SecureNote(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return MergeSemantics(
      child: Row(
        key: const Key('give-secure-note'),
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          KIcon(KIcons.lock, size: KSize.iconXs, color: k.muted),
          const SizedBox(width: KSpace.sm),
          Flexible(
            child: Text(text, style: KharisText.caption.copyWith(color: k.muted)),
          ),
        ],
      ),
    );
  }
}

// ── Gift Aid ─────────────────────────────────────────────────────────────────

/// The Gift Aid switch, and how the gift is paid.
class _GiftAidCard extends StatelessWidget {
  const _GiftAidCard({required this.giftAid, required this.onChanged});

  final bool giftAid;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return KCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MergeSemantics(
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                key: const Key('give-gift-aid'),
                onTap: () => onChanged(!giftAid),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    KSpace.xxl,
                    KSpace.xl,
                    KSpace.xl,
                    KSpace.xl,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Add Gift Aid',
                              style: KharisText.title.copyWith(color: k.text),
                            ),
                            const SizedBox(height: KSpace.xxs),
                            Text(
                              'Kharis can claim 25p for every £1 you '
                              'give, at no cost to you, if you pay UK tax.',
                              style: KharisText.meta.copyWith(color: k.muted),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: KSpace.xl),
                      KSwitch(value: giftAid, onChanged: onChanged),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Divider(height: 1, thickness: 1, color: k.line),
          MergeSemantics(
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: KSpace.xxl,
                vertical: KSpace.xl,
              ),
              child: Row(
                children: [
                  const KIconTile(KIcons.card),
                  const SizedBox(width: KSpace.xl),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Card, Apple Pay or Google Pay',
                          style: KharisText.link.copyWith(color: k.text),
                        ),
                        Text(
                          'On your branch’s secure Tithe.ly page',
                          style: KharisText.meta.copyWith(color: k.muted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Other amount ─────────────────────────────────────────────────────────────

/// Pounds and pence as typed: up to 6 digits of pounds, then optionally a
/// point and up to 2 digits of pence ("1", "1.", "1.5", "1.50").
final RegExp _typedMoney = RegExp(r'^\d{0,6}(\.\d{0,2})?$');

/// Types an amount in pounds and pence. Pops it in pence, or nothing.
class _AmountSheet extends StatefulWidget {
  const _AmountSheet({required this.initial});

  /// In pence.
  final int initial;

  @override
  State<_AmountSheet> createState() => _AmountSheetState();
}

class _AmountSheetState extends State<_AmountSheet> {
  // "50" for £50, "1.50" for £1.50: the figure without "£" or commas.
  late final TextEditingController _controller = TextEditingController(
    text: kMoney(widget.initial).replaceAll(RegExp('[£,]'), ''),
  );

  int? get _typed => parsePence(_controller.text);

  /// Why the typed amount cannot be given, or null when it can.
  String? get _problem {
    final v = _typed;
    if (v == null) return null;
    if (v < kGiveMinAmount) {
      return 'The smallest gift here is ${kMoney(kGiveMinAmount)}.';
    }
    if (v > kGiveMaxAmount) {
      return 'For more than ${kMoney(kGiveMaxAmount)}, type it on the next '
          'page.';
    }
    return null;
  }

  int? get _value => _problem == null ? _typed : null;

  void _done() {
    final v = _value;
    if (v != null) Navigator.of(context).pop(v);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          KTextField(
            key: const Key('give-amount-field'),
            label: 'Amount in pounds',
            hint: 'e.g. 1.50 or 120',
            controller: _controller,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(
              decimal: true,
            ),
            textInputAction: TextInputAction.done,
            inputFormatters: [
              TextInputFormatter.withFunction(
                (old, next) => _typedMoney.hasMatch(next.text) ? next : old,
              ),
            ],
            onChanged: (_) => setState(() {}),
            onFieldSubmitted: (_) => _done(),
          ),
          if (_problem case final problem?) ...[
            const SizedBox(height: KSpace.sm),
            KInlineError(problem),
          ],
          const SizedBox(height: KSpace.x3),
          KButton(
            key: const Key('give-amount-done'),
            label: 'Done',
            expand: true,
            onPressed: _value == null ? null : _done,
          ),
        ],
      ),
    );
  }
}

// ── Scripture card ────────────────────────────────────────────────────────────

/// 2 Corinthians 9:7 (KJV, public domain) on the highlight tint.
class _ScriptureCard extends StatelessWidget {
  const _ScriptureCard();

  static const String _verse =
      '“Every man according as he purposeth in his heart, so let him '
      'give; not grudgingly, or of necessity: for God loveth a cheerful '
      'giver.”';
  static const String _reference = '2 Corinthians 9:7 · KJV';

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return MergeSemantics(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: k.highlightTint,
          borderRadius: const BorderRadius.all(Radius.circular(KRadius.card)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: KSpace.x3,
            vertical: KSpace.xxl,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_verse, style: KharisText.title.copyWith(color: k.text)),
              const SizedBox(height: KSpace.sm),
              Text(
                _reference.toUpperCase(),
                semanticsLabel: _reference,
                style: KharisText.overline.copyWith(color: k.highlightText),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Bank transfer card ──────────────────────────────────────────────────────

class _BankTransferCard extends StatelessWidget {
  const _BankTransferCard({required this.rows, required this.recipient});

  final List<(String, String)> rows;
  final String recipient;

  Future<void> _copy(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: _rowsText(rows)));
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Bank details copied'),
          duration: Duration(milliseconds: 1700),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return KCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const KIconTile(KIcons.card),
              const SizedBox(width: KSpace.xl),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Bank transfer',
                      style: KharisText.title.copyWith(color: k.text),
                    ),
                    Text(
                      'To $recipient',
                      style: KharisText.meta.copyWith(color: k.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: KSpace.xxl),
          for (final (label, value) in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: KSpace.md),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: KharisText.meta.copyWith(color: k.muted)),
                  const SizedBox(width: KSpace.xl),
                  // The value takes the rest and wraps: a 22-character IBAN
                  // at large text never pushes the row off a small phone.
                  Expanded(
                    child: SelectableText(
                      value,
                      textAlign: TextAlign.end,
                      style: KharisText.itemTitle.copyWith(color: k.text),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: KSpace.sm),
          KButton(
            label: 'Copy bank details',
            variant: KButtonVariant.outline,
            expand: true,
            onPressed: () => _copy(context),
          ),
        ],
      ),
    );
  }
}
