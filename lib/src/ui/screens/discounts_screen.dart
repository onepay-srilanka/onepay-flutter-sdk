import 'package:flutter/material.dart';

import '../../controller/payment_controller.dart';
import '../../theme/onepay_motion.dart';
import '../../theme/onepay_tokens.dart';
import '../../util/card_input.dart';
import '../widgets/components.dart';
import '../widgets/discount_widgets.dart';
import '../widgets/motion_widgets.dart';
import 'screen_shell.dart';

/// The bank offers for this payment. Choosing one applies it and opens the
/// card form; "Pay without a discount" is always there.
class DiscountsScreen extends StatefulWidget {
  const DiscountsScreen({required this.controller, super.key});

  final PaymentController controller;

  @override
  State<DiscountsScreen> createState() => _DiscountsScreenState();
}

class _DiscountsScreenState extends State<DiscountsScreen> {
  final _scroll = ScrollController();
  DiscountProblem? _shown;

  PaymentController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    _shown = c.discountProblem;
    c.addListener(_onChange);
  }

  @override
  void dispose() {
    c.removeListener(_onChange);
    _scroll.dispose();
    super.dispose();
  }

  /// The notice sits above the offers: bring it into view when it appears.
  void _onChange() {
    final problem = c.discountProblem;
    if (problem != null && _shown == null && _scroll.hasClients) {
      _scroll.jumpTo(0);
    }
    _shown = problem;
  }

  @override
  Widget build(BuildContext context) {
    final t = OnepayTokens.of(context);
    final full = formatMoney(c.fullAmountMinor, c.request.currency);
    final problem = c.discountProblem;
    return ScreenIn(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              // Everything above the buttons scrolls together, so large text
              // and small screens never overflow.
              child: ListView(
                controller: _scroll,
                padding: const EdgeInsets.only(top: 18),
                physics: const ClampingScrollPhysics(),
                children: [
                  Semantics(
                    header: true,
                    child: Text('Card discounts', style: t.title),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    "Choose an offer, then pay with that bank's card.",
                    style: t.support.copyWith(height: 1.45),
                  ),
                  const SizedBox(height: 14),
                  if (problem != null) ...[
                    DiscountNotice(
                      key: ValueKey(problem),
                      title: discountProblemTitle(problem),
                      message: switch (problem) {
                        DiscountProblem.notApplied =>
                          'Your total is still $full. Try again or choose '
                              'another offer.',
                        DiscountProblem.notRemoved =>
                          'Check your connection and try again. No money was '
                              'taken.',
                      },
                    ),
                    const SizedBox(height: 14),
                  ],
                  ..._content(full),
                ],
              ),
            ),
            const SizedBox(height: 14),
            if (c.discountsState == DiscountsState.error) ...[
              PayButton(label: 'Try again', onPressed: c.retryDiscounts),
              const SizedBox(height: 14),
            ],
            OutlineButtonX(
              label:
                  c.resettingDiscount && c.applyingDiscountId == null
                      ? 'Removing discount…'
                      : 'Pay without a discount',
              onPressed: c.discountBusy ? null : c.payWithoutDiscount,
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _content(String full) {
    switch (c.discountsState) {
      case DiscountsState.idle || DiscountsState.loading:
        return const [_DiscountsSkeleton()];
      case DiscountsState.error:
        return [
          _Message(
            title: "Couldn't load discounts",
            message: 'You can try again, or pay the full $full now.',
          ),
        ];
      case DiscountsState.ready when c.discounts.isEmpty:
        return [
          _Message(
            title: 'No discounts for this payment',
            message: 'You can pay the full $full now.',
          ),
        ];
      case DiscountsState.ready:
        return [
          for (final (i, d) in c.discounts.indexed)
            Padding(
              key: ValueKey(d.discountId),
              padding: EdgeInsets.only(top: i == 0 ? 0 : 10),
              child: StaggerRow(
                // Rows further down are below the fold when they enter.
                index: i.clamp(0, 5),
                child: DiscountRow(
                  discount: d,
                  currency: c.request.currency,
                  applied: c.isApplied(d),
                  busy: c.applyingDiscountId == d.discountId,
                  onPressed: c.discountBusy ? null : () => c.chooseDiscount(d),
                ),
              ),
            ),
        ];
    }
  }
}

String discountProblemTitle(DiscountProblem problem) => switch (problem) {
  DiscountProblem.notApplied => 'Discount not applied',
  DiscountProblem.notRemoved => 'Discount not removed',
};

class _DiscountsSkeleton extends StatelessWidget {
  const _DiscountsSkeleton();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      liveRegion: true,
      label: 'Loading discounts',
      child: ExcludeSemantics(
        child: Column(
          children: [
            for (var i = 0; i < 4; i++) ...[
              if (i > 0) const SizedBox(height: 10),
              const ShimmerBox(height: 72, radius: 16),
            ],
          ],
        ),
      ),
    );
  }
}

/// Amber card for a list that did not load or came back empty.
class _Message extends StatelessWidget {
  const _Message({required this.title, required this.message});

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final t = OnepayTokens.of(context);
    final m = OnepayMotion.of(context);
    return Entrance(
      duration: m.pop,
      fromScale: 0.7,
      child: Semantics(
        container: true,
        liveRegion: true,
        label: '$title. $message',
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: t.amberBg,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: t.amberBorder),
          ),
          child: ExcludeSemantics(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 32,
                  height: 32,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: t.amber,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    '!',
                    style: t.text(
                      16,
                      weight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: t.text(17, weight: FontWeight.w600)),
                      const SizedBox(height: 4),
                      Text(message, style: t.body),
                    ],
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
