import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../../api/discount.dart';
import '../../controller/payment_controller.dart';
import '../../theme/onepay_motion.dart';
import '../../theme/onepay_tokens.dart';
import '../screens/card_screen.dart';
import '../screens/discounts_screen.dart';
import '../screens/hosted_screen.dart';
import '../screens/methods_screen.dart';
import '../screens/status_screens.dart';
import '../widgets/components.dart';
import '../widgets/onepay_icon.dart';

/// Height of the "Save this card with Onepay" toggle (68) plus the gap above
/// it (14). The card step is this much shorter when card saving is off, so no
/// empty band is left between the card fields and the Pay button.
const _saveCardToggleExtent = 82.0;

/// Room for a discount notice (two or three lines) and the gap under it.
const _discountNoticeExtent = 90.0;

/// Extra height of "This card isn't in the offer" over the applied strip.
const _discountMismatchExtent = 38.0;

/// Below this height the amount chip and the trust footer make way for the
/// step itself: a keyboard in landscape or on a very small phone.
const _minHeightForChrome = 300.0;

/// Sheet heights per step, from the canvas (logical pixels at 390 x 844).
double _heightFor(
  PaymentStep step, {
  required bool nativeShown,
  required bool cardSavingShown,
  required bool recoverable,
  required bool discountProblem,
  required bool walletProblem,
  required bool discountMismatch,
  required bool discountsFailed,
}) {
  switch (step) {
    case PaymentStep.methods:
      // GPay button (52) + gap (10) + divider (24) + gap (10) are removed
      // when no native wallet is shown.
      return nativeShown ? 666 : 570;
    case PaymentStep.discounts:
      return (discountsFailed ? 536 : 650) +
          (discountProblem ? _discountNoticeExtent : 0);
    case PaymentStep.card:
      return (cardSavingShown ? 666 : 666 - _saveCardToggleExtent) +
          (discountMismatch ? _discountMismatchExtent : 0) +
          (discountProblem ? _discountNoticeExtent : 0);
    case PaymentStep.hosted:
      return 776;
    case PaymentStep.wallet:
    case PaymentStep.walletWait:
      return 576 + (walletProblem ? _discountNoticeExtent : 0);
    case PaymentStep.processing:
      return 446;
    case PaymentStep.success:
      // Only for the first frame: the sheet then fits its content, see
      // [_SheetState._fitReceipt].
      return 500;
    case PaymentStep.failed:
      // The short retry card keeps the amount chip; the final failure is a
      // receipt-style card without it, fitted to its content like the Paid
      // screen.
      return recoverable ? 536 : 580;
  }
}

/// Journey progress per step.
double _journeyFor(PaymentStep step) {
  switch (step) {
    case PaymentStep.methods:
      return 0.18;
    case PaymentStep.discounts:
      return 0.30;
    case PaymentStep.card:
    case PaymentStep.wallet:
    case PaymentStep.walletWait:
      return 0.45;
    case PaymentStep.hosted:
      return 0.70;
    case PaymentStep.processing:
      return 0.85;
    case PaymentStep.success:
    case PaymentStep.failed:
      return 1;
  }
}

/// Scrim + bottom sheet. [animation] is the route animation (0 → 1).
class OnepaySheetHost extends StatelessWidget {
  const OnepaySheetHost({
    required this.controller,
    required this.animation,
    super.key,
  });

  final PaymentController controller;
  final Animation<double> animation;

  @override
  Widget build(BuildContext context) {
    final t = OnepayTokens.of(context);
    final m = OnepayMotion.of(context);
    final scrimFraction =
        m.sheetOpen.inMilliseconds == 0
            ? 1.0
            : m.scrim.inMilliseconds / m.sheetOpen.inMilliseconds;
    final scrimAnim = CurvedAnimation(
      parent: animation,
      curve: Interval(0, scrimFraction, curve: Curves.ease),
    );
    final sheetAnim = CurvedAnimation(
      parent: animation,
      curve: OnepayMotion.curve,
      reverseCurve: Curves.easeInCubic,
    );

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && controller.canClose) controller.close();
      },
      child: Material(
        type: MaterialType.transparency,
        child: Stack(
          children: [
            // Scrim: pine at 46% with a 2 px blur.
            Positioned.fill(
              child: FadeTransition(
                opacity: scrimAnim,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    if (controller.step == PaymentStep.methods) {
                      controller.close();
                    }
                  },
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 2, sigmaY: 2),
                    child: ColoredBox(color: t.scrim),
                  ),
                ),
              ),
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: AnimatedBuilder(
                animation: sheetAnim,
                builder: (context, child) {
                  final h = MediaQuery.sizeOf(context).height;
                  return Transform.translate(
                    offset: Offset(0, h * (1 - sheetAnim.value)),
                    child: child,
                  );
                },
                child: _Sheet(controller: controller),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Free space above the button of the Paid and final failed screens, on top of
/// their 28 px gap. Small screens use it up before the content has to scroll.
const _receiptBreathing = 92.0;

/// Safe area below the sheet beyond the 24 px every step already includes.
double _safeExtra(MediaQueryData media) =>
    (media.padding.bottom - 24).clamp(0.0, 40.0);

class _Sheet extends StatefulWidget {
  const _Sheet({required this.controller});

  final PaymentController controller;

  @override
  State<_Sheet> createState() => _SheetState();
}

class _SheetState extends State<_Sheet> {
  final _columnKey = GlobalKey();
  final _bodyKey = GlobalKey();

  /// Height, without [_safeExtra], that fits the Paid or the final failed
  /// screen. Their rows depend on the discount, "Save receipt", the failure
  /// text, the auto-return line, wrapping values and the text size.
  double? _receiptHeight;

  void _fitReceipt(double content) {
    final column = _columnKey.currentContext?.size;
    final body = _bodyKey.currentContext?.size;
    if (!mounted || column == null || body == null) return;
    // Grabber row and footer. The safe area is added again in build, where it
    // may have changed.
    final chrome =
        column.height - body.height - _safeExtra(MediaQuery.of(context));
    setState(
      () =>
          _receiptHeight =
              (chrome + content + _receiptBreathing).ceilToDouble(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = OnepayTokens.of(context);
    final m = OnepayMotion.of(context);
    final media = MediaQuery.of(context);
    final keyboard = media.viewInsets.bottom;

    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final c = widget.controller;
        final step = c.step;
        final nativeShown = c.nativeWalletShown;
        final safeExtra = _safeExtra(media);
        final finalFailure =
            step == PaymentStep.failed && !c.recoverableFailure;
        final fitted =
            step == PaymentStep.success || finalFailure ? _receiptHeight : null;
        final wanted =
            (fitted ??
                _heightFor(
                  step,
                  nativeShown: nativeShown,
                  cardSavingShown: c.config.allowCardSaving,
                  recoverable: c.recoverableFailure,
                  discountProblem: c.discountProblem != null,
                  walletProblem: c.walletProblem != null,
                  discountMismatch: c.cardMatch == DiscountCardMatch.mismatch,
                  discountsFailed: c.discountsState == DiscountsState.error,
                )) +
            safeExtra;
        final available = media.size.height - media.padding.top - 8 - keyboard;
        final height = wanted > available ? math.max(0.0, available) : wanted;

        final compact = step != PaymentStep.methods;
        final showChip = switch (step) {
          PaymentStep.success => false,
          PaymentStep.failed => c.recoverableFailure,
          _ => true,
        };
        final showClose = c.canClose;
        final showBack = c.canGoBack && !(step == PaymentStep.walletWait);

        final body = switch (step) {
          PaymentStep.methods => MethodsScreen(controller: c),
          PaymentStep.discounts => DiscountsScreen(controller: c),
          PaymentStep.card => CardScreen(controller: c),
          PaymentStep.hosted => HostedScreen(controller: c),
          PaymentStep.wallet ||
          PaymentStep.walletWait => WalletScreen(controller: c),
          PaymentStep.processing => ProcessingScreen(controller: c),
          PaymentStep.success => SuccessScreen(
            controller: c,
            onNaturalHeight: _fitReceipt,
          ),
          PaymentStep.failed =>
            c.recoverableFailure
                ? FailedRetryScreen(controller: c)
                : FailedScreen(controller: c, onNaturalHeight: _fitReceipt),
        };
        // Wallet entry and waiting share one screen (no re-entrance).
        final bodyKey =
            step == PaymentStep.walletWait ? PaymentStep.wallet : step;

        return Padding(
          padding: EdgeInsets.only(bottom: keyboard),
          child: AnimatedContainer(
            duration: m.sheetHeight,
            curve: OnepayMotion.curve,
            height: height,
            width: double.infinity,
            decoration: BoxDecoration(
              color: t.sheet,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(28),
              ),
              boxShadow: [t.shadow],
            ),
            clipBehavior: Clip.antiAlias,
            // By the height of this frame, which lags behind [height] while the
            // sheet animates.
            child: LayoutBuilder(
              builder: (context, box) {
                final tight = box.maxHeight < _minHeightForChrome;
                return Stack(
                  children: [
                    Column(
                      key: _columnKey,
                      children: [
                        // Grabber row (close / back sit on it).
                        SizedBox(
                          height: 42,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              Align(
                                alignment: Alignment.topCenter,
                                child: AnimatedSwitcher(
                                  duration: m.sheetHeight,
                                  child:
                                      c.sessionEndingSoon
                                          ? _SessionWarning(
                                            key: const ValueKey('session'),
                                            secondsLeft: c.sessionSecondsLeft,
                                          )
                                          : Padding(
                                            key: const ValueKey('grabber'),
                                            padding: const EdgeInsets.only(
                                              top: 10,
                                            ),
                                            child: Container(
                                              width: 40,
                                              height: 4,
                                              decoration: BoxDecoration(
                                                color: t.line,
                                                borderRadius:
                                                    BorderRadius.circular(2),
                                              ),
                                            ),
                                          ),
                                ),
                              ),
                              if (showClose)
                                Positioned(
                                  right: 8,
                                  top: 4,
                                  child: CircleIconButton(
                                    glyph: OnepayGlyph.close,
                                    label: 'Close payment sheet',
                                    onPressed: c.close,
                                  ),
                                ),
                              if (showBack)
                                Positioned(
                                  left: 8,
                                  top: 4,
                                  child: CircleIconButton(
                                    glyph: OnepayGlyph.back,
                                    label: 'Back',
                                    onPressed: c.back,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (showChip)
                          Visibility(
                            visible: !tight,
                            child: AmountChip(
                              request: c.request,
                              compact: compact,
                              amountMinor: c.payableMinor,
                              fullAmountMinor: c.fullAmountMinor,
                              discountPercent:
                                  c.hasDiscount ? c.discountPercentLabel : null,
                            ),
                          ),
                        Expanded(
                          key: _bodyKey,
                          child: KeyedSubtree(
                            key: ValueKey(bodyKey),
                            child: body,
                          ),
                        ),
                        Visibility(visible: !tight, child: const TrustFooter()),
                      ],
                    ),
                    // Journey line, pinned to the top edge.
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: _JourneyLine(
                        progress: _journeyFor(step),
                        failed:
                            step == PaymentStep.failed && !c.recoverableFailure,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        );
      },
    );
  }
}

/// "Your payment session ends in 0:45", in place of the grabber while the
/// session's last minute runs. The sheet closes by itself when it reaches 0.
class _SessionWarning extends StatelessWidget {
  const _SessionWarning({required this.secondsLeft, super.key});

  final int secondsLeft;

  @override
  Widget build(BuildContext context) {
    final t = OnepayTokens.of(context);
    final minutes = secondsLeft ~/ 60;
    final seconds = (secondsLeft % 60).toString().padLeft(2, '0');
    final text = 'Your payment session ends in $minutes:$seconds';
    return Padding(
      // Clear of the back and close buttons on either side.
      padding: const EdgeInsets.fromLTRB(56, 8, 56, 0),
      child: Semantics(
        liveRegion: true,
        label: text,
        child: ExcludeSemantics(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: t.amberBg,
              border: Border.all(color: t.amberBorder),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: t.amber,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.text(12, weight: FontWeight.w600, color: t.amber),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _JourneyLine extends StatelessWidget {
  const _JourneyLine({required this.progress, this.failed = false});

  final double progress;

  /// Turns the line red when the payment failed.
  final bool failed;

  @override
  Widget build(BuildContext context) {
    final t = OnepayTokens.of(context);
    final m = OnepayMotion.of(context);
    return ExcludeSemantics(
      child: SizedBox(
        height: 3,
        child: ColoredBox(
          color: t.line2,
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: progress),
            duration: m.journey,
            curve: OnepayMotion.curve,
            builder:
                (context, v, _) => Align(
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: v,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: failed ? t.brick : t.leaf,
                        borderRadius: const BorderRadius.horizontal(
                          right: Radius.circular(2),
                        ),
                      ),
                      child: const SizedBox(height: 3),
                    ),
                  ),
                ),
          ),
        ),
      ),
    );
  }
}
