import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:scale/scale.dart';

void main() {
  const policy = UiScale.standard;
  const smallestPhone = Size(320, 568);

  group('the stored choice', () {
    test('the default is a constant a const settings class can use, and the standard policy offers it', () {
      const fieldDefault = defaultUiScalePercent;

      expect(policy.defaultPercent, fieldDefault);
      expect(policy.choices, contains(fieldDefault));
    });

    test('reads back as itself for every choice', () {
      for (final percent in policy.choices) {
        expect(policy.percentFrom(percent), percent);
        expect(policy.percentFrom(percent.toDouble()), percent);
      }
    });

    test('reads as 100 percent when it is not one of the choices', () {
      for (final stored in [105, 0, -50, 5000, 'large', null, true]) {
        expect(policy.percentFrom(stored), 100, reason: '$stored');
      }
    });
  });

  group('what a screen can hold', () {
    test('the smallest phone is never made larger, in either orientation', () {
      for (final screen in [smallestPhone, const Size(568, 320)]) {
        expect(policy.maxFor(screen), 1.0);
        expect(policy.effective(percent: 200, screen: screen), 1.0);
        expect(policy.choicesFor(screen), [80, 90, 100]);
      }
    });

    test('making things smaller is always allowed', () {
      expect(policy.effective(percent: 80, screen: smallestPhone), 0.8);
      expect(policy.effective(percent: 80, screen: const Size(280, 500)), 0.8);
    });

    test('a screen already below the smallest layout is not made larger either', () {
      expect(policy.effective(percent: 150, screen: const Size(280, 500)), 1.0);
    });

    test('a 360 wide phone fits 110 percent but not 125', () {
      const phone = Size(360, 800);

      expect(policy.maxFor(phone), 1.125);
      expect(policy.effective(percent: 110, screen: phone), 1.1);
      expect(policy.effective(percent: 150, screen: phone), 1.125);
      expect(policy.choicesFor(phone), [80, 90, 100, 110]);
    });

    test('a phone on its side is limited by its height', () {
      const sideways = Size(800, 360);

      expect(policy.maxFor(sideways), 1.125);
      expect(policy.choicesFor(sideways), [80, 90, 100, 110]);
    });

    test('a desktop window offers every choice', () {
      expect(policy.choicesFor(const Size(1920, 1080)), policy.choices);
      expect(policy.effective(percent: 200, screen: const Size(3440, 1377)), 2.0);
    });

    test('whatever the choice, the layout never gets smaller than the smallest phone', () {
      for (var width = 320.0; width <= 2400; width += 20) {
        for (var height = 568.0; height <= 1600; height += 24) {
          for (final screen in [Size(width, height), Size(height, width)]) {
            for (final percent in policy.choices) {
              final layout = screen / policy.effective(percent: percent, screen: screen);
              expect(layout.shortestSide, greaterThanOrEqualTo(policy.minLayoutShortSide - 1e-9), reason: '$percent on $screen');
              expect(layout.longestSide, greaterThanOrEqualTo(policy.minLayoutLongSide - 1e-9), reason: '$percent on $screen');
            }
          }
        }
      }
    });

    test('every offered choice is applied in full', () {
      for (final screen in const [Size(320, 568), Size(360, 800), Size(390, 844), Size(412, 915), Size(800, 360), Size(1440, 900)]) {
        for (final percent in policy.choicesFor(screen)) {
          expect(policy.effective(percent: percent, screen: screen), closeTo(percent / 100, 1e-9), reason: '$percent on $screen');
        }
      }
    });
  });

  group('another policy', () {
    test('keeps the layout above its own minimum', () {
      const roomier = UiScale(minLayoutShortSide: 360, minLayoutLongSide: 640);

      expect(roomier.maxFor(const Size(360, 800)), 1.0);
      expect(roomier.maxFor(const Size(720, 1280)), 2.0);
    });

    test('offers and reads only its own choices', () {
      const two = UiScale(choices: [100, 150], defaultPercent: 100);

      expect(two.choicesFor(const Size(1440, 900)), [100, 150]);
      expect(two.percentFrom(125), 100);
      expect(two.percentFrom(150), 150);
    });
  });
}
