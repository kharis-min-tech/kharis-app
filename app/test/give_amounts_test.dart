// Amounts on Give: pence, as people type them, Gift Aid, and the hint.

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kharis_app/features/giving/data/giving_pages.dart';
import 'package:kharis_app/features/giving/presentation/screens/giving_screen.dart';
import 'package:kharis_app/ui/components/components.dart';

void main() {
  group('Give copy', () {
    test('kMoney shows pence only when there are some, and groups '
        'thousands', () {
      expect(kMoney(500), '£5');
      expect(kMoney(150), '£1.50');
      expect(kMoney(5), '£0.05');
      expect(kMoney(125000), '£1,250');
      expect(kMoney(10000000), '£100,000');
    });

    test('parsePence reads pounds and pence as people type them', () {
      expect(parsePence('120'), 12000);
      expect(parsePence('1.5'), 150);
      expect(parsePence('1.50'), 150);
      expect(parsePence('1.'), 100);
      expect(parsePence('£1,250.05'), 125005);
      expect(parsePence(''), isNull);
      expect(parsePence('1.505'), isNull);
      expect(parsePence('abc'), isNull);
    });

    test('Gift Aid adds 25p per £1, rounded down to the penny', () {
      expect(giveTotalLabel(5000, giftAid: true), '£62.50');
      expect(giveTotalLabel(4000, giftAid: true), '£50');
      expect(giveTotalLabel(100100, giftAid: true), '£1,251.25');
      expect(giveTotalLabel(150, giftAid: true), '£1.87');
      expect(giveTotalLabel(5000, giftAid: false), '£50');
    });

    test('the hint names only what the form still needs', () {
      expect(giveNextPageHint(GivingFrequency.oneOff, giftAid: false), isNull);
      expect(
        giveNextPageHint(GivingFrequency.oneOff, giftAid: true),
        'On the next page, choose Yes to Claim Gift Aid.',
      );
      expect(
        giveNextPageHint(GivingFrequency.monthly, giftAid: false),
        'On the next page, choose Monthly.',
      );
    });
  });

  group('Text giving', () {
    test('the helper names the limit, and what is wrong over it', () {
      expect(textGivingHelper(5), '£1 to £20 per text');
      expect(textGivingHelper(null), '£1 to £20 per text');
      expect(textGivingHelper(20), '£20 is the most you can give by text');
      expect(
        textGivingHelper(25),
        'Text giving stops at £20. For more, give Online.',
      );
    });

    test('the Messages link: iOS takes the body after &, Android after ?', () {
      expect(
        textGivingUri(5, platform: TargetPlatform.iOS).toString(),
        'sms:70085&body=KCGIVE%205',
      );
      expect(
        textGivingUri(5, platform: TargetPlatform.android).toString(),
        'sms:70085?body=KCGIVE%205',
      );
    });
  });

  test('the IBAN reads in fours', () {
    expect(groupIban('GB88BUKB20718280608335'), 'GB88 BUKB 2071 8280 6083 35');
  });

  group('KharisText.noOrphan', () {
    final nbsp = String.fromCharCode(0xA0);
    final joiner = String.fromCharCode(0x2060);

    test('joins the last two words', () {
      expect(
        KharisText.noOrphan('if you pay UK tax.'),
        'if you pay UK${nbsp}tax.',
      );
    });

    test('keeps a hyphenated word at the end whole', () {
      expect(
        KharisText.noOrphan('Tithe · one-off gift'),
        'Tithe · one-${joiner}off${nbsp}gift',
      );
    });

    test('leaves one word, and earlier hyphens, alone', () {
      expect(KharisText.noOrphan('Copied'), 'Copied');
      expect(
        KharisText.noOrphan('pay-as-you-go top up'),
        'pay-as-you-go top${nbsp}up',
      );
    });
  });
}
