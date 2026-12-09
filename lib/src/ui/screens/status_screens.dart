import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../controller/payment_controller.dart';
import '../../theme/onepay_motion.dart';
import '../../theme/onepay_tokens.dart';
import '../../util/card_input.dart';
import '../widgets/components.dart';
import '../widgets/discount_widgets.dart';
import '../widgets/motion_widgets.dart';
import '../widgets/onepay_icon.dart';
import 'screen_shell.dart';

// ============================ Wallet ========================================

class WalletScreen extends StatefulWidget {
  const WalletScreen({required this.controller, super.key});

  final PaymentController controller;

  @override
  State<WalletScreen> createState() => _WalletScreenState();
}

class _WalletScreenState extends State<WalletScreen> {
  late final TextEditingController _phone;

  PaymentController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    _phone = TextEditingController(text: c.phone);
  }

  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  Future<void> _openWalletApp() async {
    final link = c.walletAppLink;
    if (link == null) return;
    try {
      await launchUrl(link, mode: LaunchMode.externalApplication);
    } on Object {
      // The wallet app may not be installed; the sheet keeps waiting.
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OnepayTokens.of(context);
    final w = c.wallet;
    final waiting = c.step == PaymentStep.walletWait;
    final mm = c.countdownSeconds ~/ 60;
    final ss = (c.countdownSeconds % 60).toString().padLeft(2, '0');
    return ScreenIn(
      child: ScrollableBody(
        children: [
          Row(
            children: [
              WalletMark(wallet: w, size: 40, radius: 12, fontSize: 16),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text('Pay with ${w.name}', style: t.title),
                    ),
                    Text(
                      "We'll send a request to approve in the ${w.name} app",
                      style: t.support,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (!waiting) ...[
            PhoneField(
              controller: _phone,
              onChanged: c.setPhone,
              enabled: !c.walletSending,
            ),
            const SizedBox(height: 14),
            if (c.walletProblem case final problem?) ...[
              DiscountNotice(
                key: ValueKey(problem),
                title: problem.title,
                message: problem.message,
              ),
              const SizedBox(height: 14),
            ],
            Text(
              'Use the number registered with ${w.name}. You\'ll have '
              '${c.config.walletApprovalTimeout.inMinutes} minutes to approve.',
              style: t.support.copyWith(height: 1.45),
            ),
            const Spacer(),
            PayButton(
              label:
                  c.walletSending ? 'Sending request…' : 'Send payment request',
              onPressed:
                  c.phoneComplete && !c.walletSending
                      ? c.sendWalletRequest
                      : null,
            ),
            const SizedBox(height: 4),
          ] else ...[
            const SizedBox(height: 10),
            const Center(child: OnepaySpinner(size: 56, stroke: 4)),
            const SizedBox(height: 16),
            Semantics(
              liveRegion: true,
              child: Text(
                'Request sent to +94 ${c.phone}',
                textAlign: TextAlign.center,
                style: t.text(17, weight: FontWeight.w600),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              c.countdownSeconds > 0
                  ? 'Open ${w.name} and approve the payment. This screen '
                      'updates by itself.'
                  : 'Checking the result with ${w.name}. Keep this open.',
              textAlign: TextAlign.center,
              style: t.body,
            ),
            const SizedBox(height: 16),
            Pulse(
              child: Semantics(
                label: 'Time left $mm minutes $ss seconds',
                child: ExcludeSemantics(
                  child: Text(
                    '$mm:$ss',
                    textAlign: TextAlign.center,
                    style: t.text(22, weight: FontWeight.w600, tracking: 0.04),
                  ),
                ),
              ),
            ),
            const Spacer(),
            if (c.walletAppLink != null) ...[
              OutlineButtonX(
                label: 'Open ${w.name}',
                height: 54,
                radius: 16,
                fontSize: 16,
                onPressed: _openWalletApp,
              ),
              const SizedBox(height: 14),
            ],
            TextActionButton(
              label: 'Use a different method',
              onPressed: c.back,
            ),
          ],
        ],
      ),
    );
  }
}

// ============================ Processing ====================================

class ProcessingScreen extends StatelessWidget {
  const ProcessingScreen({required this.controller, super.key});

  final PaymentController controller;

  @override
  Widget build(BuildContext context) {
    final t = OnepayTokens.of(context);
    return ScreenIn(
      child: Semantics(
        liveRegion: true,
        // Scrolls while the keyboard from the form before it is still up.
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 28, 24, 36),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const OnepaySpinner(size: 72, stroke: 5),
                const SizedBox(height: 18),
                Text(
                  controller.processingTitle,
                  textAlign: TextAlign.center,
                  style: t.text(18, weight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                Text(
                  controller.processingSlow
                      ? (controller.canCancelProcessing
                          ? 'This is taking longer than usual. You can keep '
                              'waiting or cancel and try again.'
                          : 'This is taking longer than usual. '
                              'Please keep this open.')
                      : 'Usually takes a few seconds. Keep this open.',
                  textAlign: TextAlign.center,
                  style: t.text(14, color: t.ink2),
                ),
                if (controller.canCancelProcessing) ...[
                  const SizedBox(height: 14),
                  TextActionButton(
                    label: 'Cancel',
                    onPressed: controller.cancelOpening,
                    size: 14,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ============================ Success =======================================

class SuccessScreen extends StatelessWidget {
  const SuccessScreen({
    required this.controller,
    this.onNaturalHeight,
    super.key,
  });

  final PaymentController controller;

  /// See [ScrollableBody.onNaturalHeight].
  final ValueChanged<double>? onNaturalHeight;

  @override
  Widget build(BuildContext context) {
    final t = OnepayTokens.of(context);
    final m = OnepayMotion.of(context);
    final c = controller;
    final r = c.receipt;
    if (r == null) return const SizedBox.shrink();
    final amount = formatMoney(r.amountMinor, r.currency);
    final amountNumber = formatAmount(r.amountMinor);

    Widget cell(String label, String value, {double tracking = 0}) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: t.text(13, color: t.chipSub)),
          const SizedBox(height: 2),
          Text(
            value,
            style: t.text(
              13,
              weight: FontWeight.w500,
              color: t.chipText,
              tracking: tracking,
            ),
          ),
        ],
      ),
    );

    return ScreenIn(
      child: ScrollableBody(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
        onNaturalHeight: onNaturalHeight,
        children: [
          Entrance(
            duration: m.pop,
            fromScale: 0.7,
            child: Semantics(
              container: true,
              liveRegion: true,
              label: 'Paid $amount to ${c.request.merchantName}',
              child: Container(
                padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
                decoration: BoxDecoration(
                  color: t.pine,
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: t.leaf,
                            shape: BoxShape.circle,
                          ),
                          alignment: Alignment.center,
                          child: const AnimatedTick(),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Paid',
                                style: t.text(
                                  22,
                                  weight: FontWeight.w600,
                                  color: t.chipText,
                                  tracking: -0.01,
                                  height: 1.15,
                                ),
                              ),
                              Text(
                                '${c.request.merchantName} has your order',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: t.text(13, color: t.chipSub),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: '${r.currency} ',
                            style: t.text(
                              15,
                              weight: FontWeight.w500,
                              color: t.chipSub,
                            ),
                          ),
                          TextSpan(
                            text: amountNumber,
                            style: t.text(
                              AmountChip.amountFontSize(amountNumber),
                              weight: FontWeight.w600,
                              color: t.chipText,
                              tracking: -0.02,
                              height: 1.05,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (r.discountMinor > 0) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 10,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          StrikeText(
                            formatMoney(
                              r.amountBeforeDiscountMinor,
                              r.currency,
                            ),
                            style: t.text(14, color: t.chipSub),
                          ),
                          DiscountBadge(
                            'You saved '
                            '${formatMoney(r.discountMinor, r.currency)}',
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 18),
                    Container(height: 1, color: const Color(0x24FFFFFF)),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        cell('Paid with', r.paidWith),
                        const SizedBox(width: 12),
                        cell('Reference', r.reference, tracking: 0.03),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        cell('Date', formatReceiptDate(r.paidAt)),
                        const SizedBox(width: 12),
                        cell('Order', r.orderId),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (c.config.onSaveReceipt != null) ...[
            const SizedBox(height: 14),
            OutlineButtonX(
              label: 'Save receipt',
              leading: OnepayIcon(OnepayGlyph.download, color: t.ink),
              onPressed: () => c.config.onSaveReceipt!(r),
            ),
          ],
          // The sheet is a little taller than this content, see onepay_sheet.dart.
          const Spacer(),
          const SizedBox(height: 28),
          PayButton(
            label: 'Back to ${c.request.merchantName}',
            onPressed: c.close,
          ),
          if (c.config.successAutoCloseDelay != null) ...[
            const SizedBox(height: 14),
            Text(
              'Returning automatically in a moment',
              textAlign: TextAlign.center,
              style: t.caption,
            ),
          ],
          const SizedBox(height: 4),
        ],
      ),
    );
  }
}

// ============================ Failed, other options =========================

/// The failure card for a payment that never reached the card service (no
/// connection, timeout, a service or setup error) or whose merchant has no
/// card gateway. Instead of the final receipt-style failure it keeps the
/// sheet open; the button depends on the error: "Try again" back to the card
/// form, or "Try another payment option" when another try cannot help.
class FailedRetryScreen extends StatelessWidget {
  const FailedRetryScreen({required this.controller, super.key});

  final PaymentController controller;

  @override
  Widget build(BuildContext context) {
    final t = OnepayTokens.of(context);
    final m = OnepayMotion.of(context);
    final c = controller;
    return ScreenIn(
      child: ScrollableBody(
        children: [
          Entrance(
            duration: m.pop,
            fromScale: 0.7,
            child: Semantics(
              container: true,
              liveRegion: true,
              label: '${c.failureTitle}. ${c.failureMessage}',
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: t.brickBg,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: t.brickBorder),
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
                          color: t.brick,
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
                            Text(
                              c.failureTitle,
                              style: t.text(17, weight: FontWeight.w600),
                            ),
                            const SizedBox(height: 4),
                            Text(c.failureMessage, style: t.body),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const Spacer(),
          const SizedBox(height: 14),
          PayButton(
            label: c.retryLabel,
            onPressed: c.discountBusy ? null : c.retry,
          ),
          if (c.offersOtherMethods) ...[
            const SizedBox(height: 14),
            OutlineButtonX(
              label: 'Choose a different method',
              onPressed: c.discountBusy ? null : c.goToMethods,
            ),
          ],
          const SizedBox(height: 2),
        ],
      ),
    );
  }
}

// ============================ Failed ========================================

/// The final failure card, laid out like the receipt: what failed, the
/// amount and whether money moved, why, and the payment's details. Closing
/// returns the failure to the merchant, who starts any new attempt.
class FailedScreen extends StatelessWidget {
  const FailedScreen({
    required this.controller,
    this.onNaturalHeight,
    super.key,
  });

  final PaymentController controller;

  /// See [ScrollableBody.onNaturalHeight].
  final ValueChanged<double>? onNaturalHeight;

  @override
  Widget build(BuildContext context) {
    final t = OnepayTokens.of(context);
    final m = OnepayMotion.of(context);
    final c = controller;
    final amount = formatAmount(c.payableMinor);
    // After an unconfirmed payment money may have moved, so never claim it
    // was not charged.
    final notCharged = c.canRetry;
    final reference = c.transaction?.ipgTransactionId;
    final tried = c.paidWith;

    Widget cell(String label, String value, {double tracking = 0}) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: t.text(13, color: t.ink2)),
          const SizedBox(height: 2),
          Text(
            value,
            style: t.text(13, weight: FontWeight.w500, tracking: tracking),
          ),
        ],
      ),
    );

    return ScreenIn(
      child: ScrollableBody(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
        onNaturalHeight: onNaturalHeight,
        children: [
          Entrance(
            duration: m.pop,
            fromScale: 0.7,
            child: Semantics(
              container: true,
              liveRegion: true,
              label: '${c.failureTitle}. ${c.failureMessage}',
              child: Container(
                padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
                decoration: BoxDecoration(
                  color: t.brickBg,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: t.brickBorder),
                ),
                child: ExcludeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: t.brick,
                              shape: BoxShape.circle,
                            ),
                            alignment: Alignment.center,
                            child: const AnimatedTick(cross: true),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Payment failed',
                                  style: t.text(
                                    22,
                                    weight: FontWeight.w600,
                                    tracking: -0.01,
                                    height: 1.15,
                                  ),
                                ),
                                Text(
                                  notCharged
                                      ? "${c.request.merchantName} didn't "
                                          'receive this payment'
                                      : "${c.request.merchantName} hasn't "
                                          'confirmed this payment',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: t.text(13, color: t.ink2),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: '${c.request.currency} ',
                              style: t.text(
                                15,
                                weight: FontWeight.w500,
                                color: t.ink2,
                              ),
                            ),
                            TextSpan(
                              text: amount,
                              style: t.text(
                                AmountChip.amountFontSize(amount),
                                weight: FontWeight.w600,
                                tracking: -0.02,
                                height: 1.05,
                              ),
                            ),
                            if (notCharged)
                              TextSpan(
                                text: '   Not charged',
                                style: t.text(
                                  13,
                                  weight: FontWeight.w600,
                                  color: t.brick,
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        c.failureTitle,
                        style: t.text(15, weight: FontWeight.w600),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        c.failureMessage,
                        style: t.text(14, color: t.ink2, height: 1.45),
                      ),
                      const SizedBox(height: 18),
                      Container(height: 1, color: t.brickBorder),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          cell('Tried with', tried.isEmpty ? '—' : tried),
                          const SizedBox(width: 12),
                          cell('Reference', reference ?? '—', tracking: 0.03),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          cell('Date', formatReceiptDate(c.failedAt)),
                          const SizedBox(width: 12),
                          cell('Order', c.request.orderId),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          // The sheet is a little taller than this content, see onepay_sheet.dart.
          const Spacer(),
          const SizedBox(height: 28),
          PayButton(
            label: 'Back to ${c.request.merchantName}',
            onPressed: c.close,
          ),
          if (c.failureAutoCloses) ...[
            const SizedBox(height: 14),
            Text(
              'Returning automatically in a moment',
              textAlign: TextAlign.center,
              style: t.caption,
            ),
          ],
          const SizedBox(height: 4),
        ],
      ),
    );
  }
}

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// "15 Nov 2026, 8.04 PM".
String formatReceiptDate(DateTime d) {
  final h12 = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final mm = d.minute.toString().padLeft(2, '0');
  final ap = d.hour >= 12 ? 'PM' : 'AM';
  return '${d.day} ${_months[d.month - 1]} ${d.year}, $h12.$mm $ap';
}
