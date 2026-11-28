// Amounts on Give: pence, as people type them, Gift Aid, and the hint.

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
}
