import 'dart:math' as math;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:kharis_app/features/giving/data/giving_pages.dart';
import 'package:kharis_app/features/onboarding/data/branch_repository.dart';
import 'package:kharis_app/shared/models/campus_config.dart';
import 'package:kharis_app/shared/providers/branch_provider.dart';
import 'package:kharis_app/shared/providers/campus_config_provider.dart';
import 'package:kharis_app/ui/components/components.dart';

/// The bank-transfer rows of [giving], in display order: label and value as
/// they are copied. The rows on screen and "Copy bank details" use the same
/// list, so what the member sees is what lands on the clipboard.
List<(String, String)> givingBankRows(GivingDetails giving) => [
  if (giving.bankName case final v?) ('Bank', v),
  if (giving.accountName case final v?) ('Account name', v),
  if (giving.accountNumber case final v?) ('Account number', v),
  if (giving.sortCode case final v?) ('Sort code', v),
  if (giving.iban case final v?) ('IBAN', v),
  if (giving.swiftBic case final v?) ('SWIFT/BIC', v),
  if (giving.reference case final v?) ('Reference', v),
];

/// Clipboard text for [givingBankRows], one `Label: value` per line.
String givingClipboardText(GivingDetails giving) =>
    _rowsText(givingBankRows(giving));

String _rowsText(List<(String, String)> rows) =>
    rows.map((r) => '${r.$1}: ${r.$2}').join('\n');

/// [iban] in groups of four for reading ("GB88 BUKB 2071 …"); it is copied
/// without the spaces.
String groupIban(String iban) => iban
    .replaceAll(' ', '')
    .replaceAllMapped(RegExp(r'.{1,4}'), (m) => '${m[0]} ')
    .trim();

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

// ── Text giving ──────────────────────────────────────────────────────────────

/// The UK text-giving number on kharis.org/giving.
const String kTextGivingNumber = '70085';

/// The word the text starts with: "KCGIVE 5".
const String kTextGivingKeyword = 'KCGIVE';

/// The most one text can give (the text-giving service's limit).
const int kTextGivingMax = 20;

/// Quick amounts for a text, in pounds.
const List<int> kTextGivingQuick = [5, 10, 15, 20];

/// Under the message: the limits, or what is wrong with the amount.
String textGivingHelper(int? pounds) {
  if (pounds != null && pounds > kTextGivingMax) {
    return 'Text giving stops at £$kTextGivingMax. For more, give Online.';
  }
  if (pounds == kTextGivingMax) {
    return '£$kTextGivingMax is the most you can give by text';
  }
  return '£1 to £$kTextGivingMax per text';
}

/// The Messages link for a text of [pounds]. iOS takes the body after `&`,
/// Android after `?`.
Uri textGivingUri(int pounds, {TargetPlatform? platform}) {
  final p = platform ?? defaultTargetPlatform;
  final body = Uri.encodeComponent('$kTextGivingKeyword $pounds');
  final sep = p == TargetPlatform.iOS || p == TargetPlatform.macOS ? '&' : '?';
  return Uri.parse('sms:$kTextGivingNumber${sep}body=$body');
}

// ── Building fund ────────────────────────────────────────────────────────────

/// The building project, word for word as kharis.org/giving shows it.
const String kBuildingFundTitle = 'Build God a House';
const String kBuildingFundText =
    'We are excited to be working towards purchasing our own church '
    'building. This project provides an opportunity for everyone to '
    'contribute to building God’s House through financial generosity.';
const String kBuildingFundButton = 'Donate towards our building project';

/// The three ways to give, in tab order.
enum GiveMethod {
  online('Online', KIcons.card),
  bank('Bank transfer', KIcons.bank),
  text('Text', KIcons.chat);

  const GiveMethod(this.label, this.icon);
  final String label;
  final String icon;
}

/// Give (`/give`).
///
/// One screen with three ways to give, as folder tabs ([KMethodTabs]):
///
/// - **Online.** For a branch that gives through Tithe.ly (almost every
///   branch on kharis.org/giving): the fund, the amount, how often and Gift
///   Aid, then one button that opens the branch's own Tithe.ly form in the
///   in-app browser with the fund and amount filled in
///   ([GivingPage.giveUri]). For any other branch, one button for its page.
///   Building fund (the same for every branch) opens into the project.
/// - **Bank transfer.** The church-wide account, each detail copied on tap.
/// - **Text.** The text-giving message, ready to send in Messages.
class GivingScreen extends ConsumerStatefulWidget {
  const GivingScreen({super.key});

  @override
  ConsumerState<GivingScreen> createState() => _GivingScreenState();
}

const Key _giveKey = Key('give-button');
const Key _buildingKey = Key('give-building-button');
const Key _textKey = Key('give-text-button');

class _GivingScreenState extends ConsumerState<GivingScreen> {
  GiveMethod _method = GiveMethod.online;
  GivingFund _fund = GivingFund.tithe;
  bool _building = false;
  int _amount = kGiveDefaultAmount;
  GivingFrequency _frequency = GivingFrequency.oneOff;

  /// Always starts off: Gift Aid needs the giver's own declaration.
  bool _giftAid = false;
  String _smsText = '5';

  /// The button whose page is opening (see [_open]); it shows a spinner
  /// and ignores taps until the page is up, so nothing opens twice.
  Key? _opening;

  /// Opens [uri] for the button [from], which shows a spinner meanwhile.
  Future<void> _open(Uri uri, {required Key from, bool inApp = true}) async {
    if (_opening != null) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _opening = from);
    final opened = await launchUrl(
      uri,
      // Giving pages open inside the app, never in another one. An in-app
      // browser tab (not a web view) keeps Apple Pay and Google Pay working
      // on the form. Messages is its own app.
      mode: inApp
          ? LaunchMode.inAppBrowserView
          : LaunchMode.externalApplication,
    ).catchError((Object _) => false);
    if (mounted) setState(() => _opening = null);
    if (opened) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            inApp
                ? 'Could not open ${uri.host}. Please try again.'
                : "Couldn't open Messages. Text $kTextGivingKeyword and an "
                      'amount to $kTextGivingNumber.',
          ),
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
    final branch = ref.watch(currentBranchProvider).valueOrNull;
    final campus = ref.watch(currentCampusProvider);
    final page = branch == null
        ? null
        : givingPageFor(
            slug: campus?.id,
            name: branch,
            studioLink: campus?.giving?.url,
            generalPage: kGivingUrl,
          );
    final recipient = givingRecipient(
      page: page,
      name: branch,
      phaseTwo: campus?.group == Branch.phaseTwoGroup,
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
                          KharisText.noOrphan(
                            'To $recipient. Thank you for giving.',
                          ),
                          key: const Key('give-recipient'),
                          style: KharisText.body.copyWith(color: k.muted),
                        ),
                        const SizedBox(height: KSpace.xxl),
                        const _ScriptureCard(),
                        const SizedBox(height: KSpace.lg + KSpace.md),
                        KMethodTabs(
                          tabs: [
                            for (final m in GiveMethod.values)
                              KMethodTab(
                                key: Key('give-method-${m.name}'),
                                label: m.label,
                                icon: m.icon,
                              ),
                          ],
                          selected: _method.index,
                          onChanged: (i) =>
                              setState(() => _method = GiveMethod.values[i]),
                          child: switch (_method) {
                            GiveMethod.online => _online(page, recipient),
                            GiveMethod.bank => const _BankDetails(
                              giving: kBuiltInGiving,
                            ),
                            GiveMethod.text => _text(),
                          },
                        ),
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

  // ── Online ───────────────────────────────────────────────────────────────

  Widget _buildingFund() => KOptionCard(
    key: const Key('give-fund-building'),
    title: 'Building fund',
    icon: KIcons.home,
    selected: _building,
    onTap: () => setState(() => _building = true),
    expanded: KHeroCard(
      fullBleed: true,
      image: const AssetImage('assets/hero/building-fund.jpg'),
      imageSemanticLabel: 'A white church with a cross, against a sunset sky',
      title: kBuildingFundTitle,
      meta: KharisText.noOrphan(kBuildingFundText),
      primaryAction: KButton(
        key: _buildingKey,
        label: kBuildingFundButton,
        maxLines: 2,
        expand: true,
        loading: _opening == _buildingKey,
        onPressed: () => _open(Uri.parse(kBuildingFundUrl), from: _buildingKey),
      ),
    ),
  );

  Widget _online(GivingPage? page, String recipient) {
    final k = context.k;
    if (page == null || !page.canPrefill) {
      // No Tithe.ly form to fill in: one button for the branch's page (or
      // the kharis.org branch list), and the building fund.
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KButton(
            key: _giveKey,
            label: 'Give to $recipient',
            size: KButtonSize.cta,
            maxLines: 2,
            expand: true,
            loading: _opening == _giveKey,
            onPressed: () =>
                _open(page?.giveUri() ?? Uri.parse(kGivingUrl), from: _giveKey),
          ),
          const SizedBox(height: KSpace.md),
          const _SecureNote(kGiveSecureNote),
          const SizedBox(height: KSpace.x3),
          _buildingFund(),
        ],
      );
    }

    final hint = giveNextPageHint(_frequency, giftAid: _giftAid);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          container: true,
          label: 'Choose where to give',
          explicitChildNodes: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final fund in GivingFund.values) ...[
                KOptionCard(
                  key: Key('give-fund-${fund.name}'),
                  title: fund.label,
                  icon: _fundIcon(fund),
                  selected: !_building && fund == _fund,
                  onTap: () => setState(() {
                    _fund = fund;
                    _building = false;
                  }),
                ),
                const SizedBox(height: KSpace.md),
              ],
              _buildingFund(),
            ],
          ),
        ),
        if (!_building) ...[
          const SizedBox(height: KSpace.x3),
          KCard(
            padding: const EdgeInsets.all(KSpace.x3 + KSpace.xxs),
            child: KAmountPicker(
              amount: _amount,
              semanticContext: '${_fund.label}, ${_frequency.caption}',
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
                    _giftAid
                        ? 'With Gift Aid, Kharis receives'
                        : 'Kharis receives',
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
            key: _giveKey,
            label: 'Give ${kMoney(_amount)} ${_frequency.buttonSuffix}',
            size: KButtonSize.cta,
            expand: true,
            loading: _opening == _giveKey,
            onPressed: () => _open(
              from: _giveKey,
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
              KharisText.noOrphan(hint),
              key: const Key('give-next-page-hint'),
              textAlign: TextAlign.center,
              style: KharisText.caption.copyWith(color: k.text),
            ),
          ],
          const SizedBox(height: KSpace.lg),
          const _SecureNote(kGiveEncryptedNote),
        ],
      ],
    );
  }

  // ── Text ─────────────────────────────────────────────────────────────────

  Widget _text() {
    final k = context.k;
    final pounds = int.tryParse(_smsText);
    final ok = pounds != null && pounds >= 1 && pounds <= kTextGivingMax;
    void set(int v) => setState(() => _smsText = '$v');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KSmsComposer(
          to: kTextGivingNumber,
          keyword: kTextGivingKeyword,
          amountText: _smsText,
          onAmountTextChanged: (t) => setState(() => _smsText = t),
          onLess: pounds != null && pounds > 1
              ? () => set(pounds > kTextGivingMax ? kTextGivingMax : pounds - 1)
              : null,
          onMore: pounds == null || pounds < kTextGivingMax
              ? () => set((pounds ?? 0) + 1)
              : null,
          helper: textGivingHelper(pounds),
          error: pounds != null && pounds > kTextGivingMax,
          quickLabels: [for (final v in kTextGivingQuick) '£$v'],
          selectedQuick: pounds == null ? -1 : kTextGivingQuick.indexOf(pounds),
          onQuick: (i) => set(kTextGivingQuick[i]),
        ),
        const SizedBox(height: KSpace.lg + KSpace.md),
        KButton(
          key: _textKey,
          loading: _opening == _textKey,
          label: 'Send in Messages',
          icon: KIcons.send,
          size: KButtonSize.cta,
          expand: true,
          onPressed: ok
              ? () => _open(textGivingUri(pounds), from: _textKey, inApp: false)
              : null,
        ),
        const SizedBox(height: KSpace.lg),
        Text(
          KharisText.noOrphan(
            'UK networks only. Giving will be added to your next phone bill '
            'or taken from your pay as you go balance.',
          ),
          textAlign: TextAlign.center,
          style: KharisText.meta.copyWith(color: k.muted),
        ),
      ],
    );
  }
}

String _fundIcon(GivingFund fund) => switch (fund) {
  GivingFund.tithe => KIcons.gift,
  GivingFund.offering => KIcons.heart,
  GivingFund.seedFaith => KIcons.sprout,
  GivingFund.altarOfSacrifice => KIcons.gem,
};

/// The lock and one line under the Give button. The lock sits inline at the
/// start of the text, so a note that wraps stays centred as one block.
class _SecureNote extends StatelessWidget {
  const _SecureNote(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return Text.rich(
      key: const Key('give-secure-note'),
      TextSpan(
        children: [
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: const EdgeInsets.only(right: KSpace.sm),
              child: KIcon(KIcons.lock, size: KSize.iconXs, color: k.muted),
            ),
          ),
          TextSpan(text: KharisText.noOrphan(text)),
        ],
      ),
      textAlign: TextAlign.center,
      style: KharisText.caption.copyWith(color: k.muted),
    );
  }
}

// ── Gift Aid ─────────────────────────────────────────────────────────────────

/// The Gift Aid switch (off until the giver turns it on), and how the gift
/// is paid.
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
                overlayColor: WidgetStatePropertyAll(k.pressedOverlay),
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
                              KharisText.noOrphan(
                                'Kharis can claim 25p for every £1 you '
                                'give, at no cost to you, if you pay UK tax.',
                              ),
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
                          KharisText.noOrphan(
                            'On your branch’s secure Tithe.ly page',
                          ),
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

// ── Bank transfer ────────────────────────────────────────────────────────────

/// The church-wide account. Each detail copies on tap (banking apps take the
/// sort code and account number in separate fields); "Copy bank details"
/// copies them all. A copied row shows a tick and "Copied" until two
/// seconds pass or another row is copied.
class _BankDetails extends StatefulWidget {
  const _BankDetails({required this.giving});

  final GivingDetails giving;

  @override
  State<_BankDetails> createState() => _BankDetailsState();
}

class _BankDetailsState extends State<_BankDetails> {
  /// The label of the row last copied, or `_all` for the whole set.
  String? _copied;
  Timer? _clear;

  static const _all = '_all';

  Future<void> _copy(String key, String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    _clear?.cancel();
    setState(() => _copied = key);
    _clear = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = null);
    });
  }

  @override
  void dispose() {
    _clear?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final rows = givingBankRows(widget.giving);
    final note = widget.giving.note;
    final all = _copied == _all;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KCard(
          padding: EdgeInsets.zero,
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, (label, value)) in rows.indexed) ...[
                  if (i > 0) Divider(height: 1, thickness: 1, color: k.line),
                  _CopyRow(
                    label: switch (label) {
                      'IBAN' || 'SWIFT/BIC' => '$label, for giving from abroad',
                      _ => label,
                    },
                    shown: label == 'IBAN' ? groupIban(value) : value,
                    copied: _copied == label,
                    onCopy: () => _copy(
                      label,
                      label == 'IBAN' ? value.replaceAll(' ', '') : value,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: KSpace.xl),
        KButton(
          key: const Key('give-copy-all'),
          label: all ? 'Bank details copied' : 'Copy bank details',
          icon: all ? KIcons.check : KIcons.copy,
          variant: KButtonVariant.outline,
          expand: true,
          onPressed: () => _copy(_all, _rowsText(rows)),
        ),
        if (note != null) ...[
          const SizedBox(height: KSpace.xl),
          Text(
            note,
            key: const ValueKey('giving-note'),
            style: KharisText.meta.copyWith(color: k.muted),
          ),
        ],
      ],
    );
  }
}

/// One bank detail: the value over its label, copied by tapping the row or
/// its copy button. Copied: a success tick and "Copied".
class _CopyRow extends StatelessWidget {
  const _CopyRow({
    required this.label,
    required this.shown,
    required this.copied,
    required this.onCopy,
  });

  final String label;
  final String shown;
  final bool copied;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return Semantics(
      button: true,
      label: copied ? '$label, $shown, copied' : 'Copy $label, $shown',
      onTap: onCopy,
      excludeSemantics: true,
      child: InkWell(
        onTap: onCopy,
        overlayColor: WidgetStatePropertyAll(k.pressedOverlay),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: KSize.listRow),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              KSpace.x3,
              KSpace.md,
              KSpace.xs,
              KSpace.md,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        shown,
                        style: KharisText.itemTitle.copyWith(color: k.text),
                      ),
                      Text(
                        label,
                        style: KharisText.meta.copyWith(color: k.muted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: KSpace.md),
                if (copied)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: KSpace.lg),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Copied',
                          style: KharisText.caption.copyWith(color: k.success),
                        ),
                        const SizedBox(width: KSpace.xs),
                        KIcon(KIcons.check, color: k.success),
                      ],
                    ),
                  )
                else
                  KIconButton(
                    icon: KIcons.copy,
                    label: 'Copy $label',
                    onPressed: onCopy,
                  ),
              ],
            ),
          ),
        ),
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
      padding: EdgeInsets.only(
        // The keyboard inset can read below zero mid-animation on iOS.
        bottom: math.max(0, MediaQuery.viewInsetsOf(context).bottom),
      ),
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
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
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
