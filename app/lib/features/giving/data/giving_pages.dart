import 'package:flutter/foundation.dart';

import '../../../shared/providers/campus_config_provider.dart';

part 'giving_pages.g.dart';

/// The funds the Give screen offers. Every branch's Tithe.ly form has each of
/// them (see `tool/generate_giving_forms.py`), so choosing one in the app
/// opens the form on that fund.
enum GivingFund {
  tithe('Tithe', 'A tenth, given first'),
  offering('Offering', "This week's offering"),
  seedFaith('Seed Faith', 'A seed sown in faith'),
  altarOfSacrifice('Altar of Sacrifice', 'A sacrificial gift');

  const GivingFund(this.label, this.meta);

  /// The fund's name, as Tithe.ly shows it.
  final String label;

  /// One line under [label] on the fund's card.
  final String meta;
}

/// How often a gift repeats.
enum GivingFrequency {
  oneOff('One-off', 'one-off gift', 'now'),
  weekly('Weekly', 'weekly', 'weekly'),
  monthly('Monthly', 'monthly', 'monthly');

  const GivingFrequency(this.label, this.caption, this.buttonSuffix);

  /// The segment label, and the option's name on the Tithe.ly form.
  final String label;

  /// Under the amount: "Tithe · one-off gift".
  final String caption;

  /// End of the Give button: "Give £50 now", "Give £50 weekly".
  final String buttonSuffix;
}

/// Where a branch's gifts are made: its Tithe.ly form, or for a branch that
/// does not give through Tithe.ly, another page.
@immutable
class GivingPage {
  /// A Tithe.ly giving form. [funds] maps each fund to its Tithe.ly fund id
  /// at this form's location.
  const GivingPage.tithely({
    required this.label,
    required String this.formId,
    this.funds = const {},
  }) : url = null;

  /// A page the app opens as it is, without filling anything in.
  const GivingPage.web({required this.label, required String this.url})
    : formId = null,
      funds = const {};

  /// The branch's name on kharis.org's dropdown, e.g. "Kharis Church London".
  final String label;
  final String? formId;
  final String? url;
  final Map<GivingFund, String> funds;

  /// Whether [giveUri] can pre-fill the fund and amount.
  bool get canPrefill => formId != null;

  /// The page to open. For a Tithe.ly form, [fund] and [amount] are filled in
  /// and the fund is locked, and a one-off gift hides the recurring options.
  ///
  /// Tithe.ly reads only `formId`, `fundId` (which also locks the fund),
  /// `amount` (in pence: `150` is £1.50) and `frequency=one-time` (which
  /// hides the recurring options) from the link: Weekly, Monthly and Gift
  /// Aid are chosen on the form itself.
  Uri giveUri({
    GivingFund? fund,
    int? amountPence,
    GivingFrequency? frequency,
  }) {
    final id = formId;
    if (id == null) return Uri.parse(url!);
    final fundId = fund == null ? null : funds[fund];
    return Uri.https('give.tithe.ly', '/', {
      'formId': id,
      'fundId': ?fundId,
      if (amountPence != null && amountPence > 0) 'amount': '$amountPence',
      if (frequency == GivingFrequency.oneOff) 'frequency': 'one-time',
    });
  }

  @override
  bool operator ==(Object other) =>
      other is GivingPage &&
      other.label == label &&
      other.formId == formId &&
      other.url == url &&
      mapEquals(other.funds, funds);

  @override
  int get hashCode => Object.hash(
    label,
    formId,
    url,
    Object.hashAllUnordered(
      funds.entries.map((e) => Object.hash(e.key, e.value)),
    ),
  );

  @override
  String toString() => 'GivingPage($label, ${formId ?? url})';
}

/// Every branch on kharis.org/giving, keyed by Content Studio slug.
Map<String, GivingPage> get kGivingPages => _generatedGivingPages;

/// Who a gift goes to, as members see the branch named: "Kharis London"
/// ([kharisBranchName]), and "Kharis Phase 2 Barking" for the Kharis Phase
/// 2 branches. The Studio's own names ("London", "KP2 Barking") are too
/// short to stand alone on Give.
///
/// A Phase 2 branch is known by [phaseTwo], a "KP2" name, or [page]'s name
/// on kharis.org's dropdown. "Kharis Church" when no branch is chosen.
String givingRecipient({
  GivingPage? page,
  String? name,
  bool phaseTwo = false,
}) {
  final n = name?.trim();
  if (n == null || n.isEmpty) return kChurchWideRecipient;
  final kp2 = RegExp(
    r'^(kp2|kharis\s+phase\s+(2|two))\s+',
    caseSensitive: false,
  );
  final label = page?.label.trim() ?? '';
  if (phaseTwo || kp2.hasMatch(n) || kp2.hasMatch(label)) {
    return 'Kharis Phase 2 ${n.replaceFirst(kp2, '')}';
  }
  return kharisBranchName(n);
}

/// The Content Studio slug kharis.org's branch [name] corresponds to:
/// "Kharis Church London" and "London" -> `london`; "Kharis Phase 2
/// Barking" and "KP2 Barking" -> `kp2-barking`.
String givingSlugFor(String name) {
  var s = name.trim().toLowerCase();
  s = s.replaceFirst(RegExp(r'^kharis\s+phase\s+(2|two)\s+'), 'kp2 ');
  s = s.replaceFirst(RegExp(r'^kharis\s+church\s+'), '');
  s = s.replaceFirst(RegExp(r'^kharis\s+'), '');
  return s
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
}

final RegExp _formIdPattern = RegExp(
  r'formId=([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})',
  caseSensitive: false,
);

/// The giving page for the member's branch, or null when kharis.org has
/// none for it (the screen then opens the kharis.org/giving dropdown).
///
/// [studioLink] is the branch's giving link from the Content Studio. When
/// set, it wins: a Tithe.ly link to a known form keeps that form's funds; any
/// other link opens as it is. [generalPage] (kharis.org/giving itself) does
/// not count as a branch link. Otherwise the branch is matched by its Studio
/// [slug], then by [name].
GivingPage? givingPageFor({
  String? slug,
  String? name,
  String? studioLink,
  String? generalPage,
}) {
  final link = studioLink?.trim();
  if (link != null && link.isNotEmpty && link != generalPage) {
    final decoded = Uri.decodeFull(link);
    final formId = decoded.contains('give.tithe.ly')
        ? _formIdPattern.firstMatch(decoded)?.group(1)?.toLowerCase()
        : null;
    final label = name ?? 'Kharis Church';
    if (formId == null) return GivingPage.web(label: label, url: link);
    for (final page in kGivingPages.values) {
      if (page.formId == formId) return page;
    }
    return GivingPage.tithely(label: label, formId: formId);
  }
  return (slug == null ? null : kGivingPages[slug]) ??
      (name == null ? null : kGivingPages[givingSlugFor(name)]);
}
