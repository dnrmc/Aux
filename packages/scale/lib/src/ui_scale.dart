import 'dart:math' as math;
import 'dart:ui';

const int defaultUiScalePercent = 100;

class UiScale {
  static const UiScale standard = UiScale();

  final List<int> choices;
  final int defaultPercent;
  final double minLayoutShortSide;
  final double minLayoutLongSide;

  const UiScale({
    this.choices = const [80, 90, 100, 110, 125, 150, 175, 200],
    this.defaultPercent = defaultUiScalePercent,
    this.minLayoutShortSide = 320,
    this.minLayoutLongSide = 568,
  });

  int percentFrom(Object? stored) =>
      stored is num && choices.contains(stored.round()) ? stored.round() : defaultPercent;

  double maxFor(Size screen) => math.max(
        1.0,
        math.min(screen.shortestSide / minLayoutShortSide, screen.longestSide / minLayoutLongSide),
      );

  double effective({required int percent, required Size screen}) {
    final requested = percent / 100;
    return requested <= 1 ? requested : math.min(requested, maxFor(screen));
  }

  List<int> choicesFor(Size screen) => [
        for (final choice in choices)
          if (choice / 100 <= maxFor(screen)) choice,
      ];
}
