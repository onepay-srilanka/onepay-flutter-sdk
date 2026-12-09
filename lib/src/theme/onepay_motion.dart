import 'package:flutter/material.dart';

/// Motion constants taken from the design canvas. Every duration collapses to
/// [Duration.zero] when the OS asks for reduced motion (see [OnepayMotion.of]).
class OnepayMotion {
  const OnepayMotion._(this.reduced);

  final bool reduced;

  /// `cubic-bezier(.22, 1, .36, 1)` — the single easing curve of the journey.
  static const Curve curve = Cubic(0.22, 1, 0.36, 1);

  static OnepayMotion of(BuildContext context) =>
      OnepayMotion._(MediaQuery.maybeDisableAnimationsOf(context) ?? false);

  Duration _d(int ms) => reduced ? Duration.zero : Duration(milliseconds: ms);

  /// Sheet slides up (translateY 100% → 0).
  Duration get sheetOpen => _d(620);

  /// Scrim fade-in.
  Duration get scrim => _d(500);

  /// Amount chip enters 180 ms after open.
  Duration get chipIn => _d(500);
  Duration get chipDelay => _d(180);

  /// Chip padding change between steps.
  Duration get chipPadding => _d(350);

  /// Method rows enter, staggered 60 ms apart after a 260 ms offset.
  Duration get rowIn => _d(450);
  Duration rowDelay(int index) => _d(260 + 60 * index);

  /// Sheet height change between steps.
  Duration get sheetHeight => _d(450);

  /// Screen cross-fade with a 10 px lift.
  Duration get screenIn => _d(340);
  static const double screenLift = 10;

  /// Journey line progress.
  Duration get journey => _d(500);

  /// Card brand badge (scale .6 → 1).
  Duration get brandIn => _d(300);

  /// Discount applied: the total counts to its new value and the old price is
  /// struck through, both after the same pause; then the badge scales in.
  /// The first two include the pause (see [discountPause]).
  Duration get amountRoll => _d(750);
  Duration get strike => _d(650);
  Duration get badgeDelay => _d(700);
  static const int discountPause = 250;

  /// Success tick stroke draw after a 250 ms pause.
  Duration get tickDraw => _d(500);
  Duration get tickDelay => _d(250);

  /// Success / failure card pop (scale .7 → 1).
  Duration get pop => _d(500);

  /// Processing ring rotation and wallet countdown pulse.
  Duration get ring => _d(1000);
  Duration get pulse => _d(1600);

  /// Toggle switch.
  Duration get toggle => _d(200);

  /// Press feedback and button opacity.
  Duration get press => _d(120);
  Duration get fade => _d(200);

  /// Hosted-page shimmer sweep.
  Duration get shimmer => _d(1400);
}
