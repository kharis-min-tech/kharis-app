// Which giving page each branch opens, and what the Give link fills in.

import 'package:flutter_test/flutter_test.dart';

import 'package:kharis_app/features/giving/data/giving_pages.dart';
import 'package:kharis_app/shared/providers/campus_config_provider.dart';

/// Every active Content Studio branch slug (November 2026).
const _studioSlugs = [
  'london',
  'accra',
  'birmingham',
  'brighton',
  'bristol',
  'chatham',
  'chelmsford',
  'coventry',
  'croydon',
  'luton',
  'northampton',
  'nottingham',
  'orpington',
  'reading',
  'kp2-barking',
  'kp2-birmingham',
  'kp2-peterborough',
  'kp2-london',
  'manchester',
  'kp2-romford',
  'kp2-southampton',
];

void main() {
  group('kGivingPages (from kharis.org/giving)', () {
    test('every Studio branch has its giving page; Freetown has none on '
        'kharis.org', () {
      for (final slug in _studioSlugs) {
        expect(givingPageFor(slug: slug), isNotNull, reason: slug);
      }
      expect(givingPageFor(slug: 'freetown', name: 'Freetown'), isNull);
    });

    test('London is the "Kharis Church London" Tithe.ly form', () {
      final london = kGivingPages['london']!;
      expect(london.label, 'Kharis Church London');
      expect(london.formId, '45055754-5d3e-4613-882e-460bc78e8d16');
    });

    test('the Phase 2 branches are their own forms, not the main ones', () {
      expect(kGivingPages['kp2-london']!.label, 'Kharis Phase 2 London');
      expect(
        kGivingPages['kp2-london']!.formId,
        isNot(kGivingPages['london']!.formId),
      );
    });

    test('every Tithe.ly form has a fund id for every fund the app offers, '
        'and no two forms share a fund', () {
      final seen = <String>{};
      for (final MapEntry(key: slug, value: page) in kGivingPages.entries) {
        if (!page.canPrefill) continue;
        expect(
          page.funds.keys.toSet(),
          GivingFund.values.toSet(),
          reason: slug,
        );
        for (final id in page.funds.values) {
          expect(seen.add(id), isTrue, reason: '$slug reuses $id');
        }
      }
    });

    test('Accra gives on the Ghana page, which is opened as it is', () {
      final accra = kGivingPages['accra']!;
      expect(accra.canPrefill, isFalse);
      expect(
        accra.giveUri(fund: GivingFund.tithe, amountPence: 5000).toString(),
        'https://kharis.org/ghana-giving/',
      );
    });
  });

  group('givingPageFor', () {
    test('matches by Studio slug, else by the branch name', () {
      final london = kGivingPages['london']!;
      expect(givingPageFor(slug: 'london'), london);
      expect(givingPageFor(name: 'London'), london);
      expect(givingPageFor(name: 'Kharis London'), london);
      expect(givingPageFor(name: 'Kharis Church London'), london);
      expect(givingPageFor(name: 'KP2 Barking'), kGivingPages['kp2-barking']);
      expect(
        givingPageFor(name: 'Kharis Phase 2 Barking'),
        kGivingPages['kp2-barking'],
      );
      expect(givingPageFor(slug: 'nowhere', name: 'Nowhere'), isNull);
    });

    test('a Studio giving link wins over the website table', () {
      final manchester = kGivingPages['manchester']!;
      // A Tithe.ly link to a known form keeps that form's funds.
      expect(
        givingPageFor(
          slug: 'london',
          studioLink: 'https://give.tithe.ly/?formId=${manchester.formId}',
        ),
        manchester,
      );
      // An unknown form still gets the amount filled in, without a fund.
      final unknown = givingPageFor(
        slug: 'london',
        name: 'London',
        studioLink:
            'https://give.tithe.ly/?formId=11111111-2222-3333-4444-555555555555',
      )!;
      expect(unknown.canPrefill, isTrue);
      expect(unknown.funds, isEmpty);
      expect(
        unknown
            .giveUri(fund: GivingFund.tithe, amountPence: 2000)
            .queryParameters,
        {'formId': '11111111-2222-3333-4444-555555555555', 'amount': '2000'},
      );
      // Any other page opens as it is.
      expect(
        givingPageFor(
          slug: 'london',
          name: 'London',
          studioLink: 'https://example.org/give',
        ),
        const GivingPage.web(label: 'London', url: 'https://example.org/give'),
      );
    });

    test('kharis.org/giving itself is not a branch link', () {
      expect(
        givingPageFor(
          slug: 'london',
          studioLink: kGivingUrl,
          generalPage: kGivingUrl,
        ),
        kGivingPages['london'],
      );
    });
  });

  group('GivingPage.giveUri', () {
    final london = kGivingPages['london']!;

    test('fills in the fund and amount, and keeps a one-off gift one-off', () {
      expect(
        london
            .giveUri(
              fund: GivingFund.seedFaith,
              amountPence: 7500,
              frequency: GivingFrequency.oneOff,
            )
            .queryParameters,
        {
          'formId': london.formId,
          'fundId': london.funds[GivingFund.seedFaith],
          'amount': '7500',
          'frequency': 'one-time',
        },
      );
    });

    test('a repeating gift leaves the frequency to the form', () {
      for (final f in [GivingFrequency.weekly, GivingFrequency.monthly]) {
        expect(
          london.giveUri(amountPence: 1000, frequency: f).queryParameters,
          {'formId': london.formId, 'amount': '1000'},
        );
      }
    });

    test('opens the form itself when nothing is chosen', () {
      expect(
        london.giveUri().toString(),
        'https://give.tithe.ly/?formId=${london.formId}',
      );
    });
  });

  group('givingRecipient', () {
    test("uses kharis.org's own name for the branch", () {
      expect(
        givingRecipient(page: kGivingPages['london'], name: 'London'),
        'Kharis Church London',
      );
      expect(
        givingRecipient(page: kGivingPages['kp2-barking'], name: 'KP2 Barking'),
        'Kharis Phase 2 Barking',
      );
    });

    test('builds it from the Studio name when kharis.org has none', () {
      expect(givingRecipient(name: 'Freetown'), 'Kharis Church Freetown');
      expect(givingRecipient(name: 'KP2 Leeds'), 'Kharis Phase 2 Leeds');
      expect(
        givingRecipient(name: 'Leeds', phaseTwo: true),
        'Kharis Phase 2 Leeds',
      );
      expect(givingRecipient(name: 'Kharis London'), 'Kharis London');
      expect(givingRecipient(), 'Kharis Church');
    });
  });

  group('building fund', () {
    test('is the kharis.org building project link, and not a branch', () {
      expect(kBuildingFundUrl, 'https://spurgeonscentre.org');
      expect(kGivingPages.keys, isNot(contains('spurgeons-centre')));
      for (final page in kGivingPages.values) {
        expect(page.url, isNot(kBuildingFundUrl));
      }
    });
  });
}
