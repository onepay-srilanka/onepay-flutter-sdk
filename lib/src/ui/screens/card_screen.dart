import 'package:flutter/material.dart';

import '../../api/discount.dart';
import '../../controller/payment_controller.dart';
import '../../theme/onepay_tokens.dart';
import '../../util/card_input.dart';
import '../widgets/components.dart';
import '../widgets/discount_widgets.dart';
import '../widgets/onepay_icon.dart';
import 'discounts_screen.dart';
import 'screen_shell.dart';

class CardScreen extends StatefulWidget {
  const CardScreen({required this.controller, super.key});

  final PaymentController controller;

  @override
  State<CardScreen> createState() => _CardScreenState();
}

class _CardScreenState extends State<CardScreen> {
  late final TextEditingController _number;
  late final TextEditingController _expiry;
  late final TextEditingController _cvv;
  late final TextEditingController _name;

  PaymentController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    _number = TextEditingController(text: c.cardNumber);
    _expiry = TextEditingController(text: c.expiry);
    _cvv = TextEditingController(text: c.cvv);
    _name = TextEditingController(text: c.holderName);
  }

  @override
  void dispose() {
    _number.dispose();
    _expiry.dispose();
    _cvv.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _scan() async {
    final scanner = c.config.onScanCard;
    if (scanner == null) return;
    final card = await scanner();
    if (card == null || !mounted) return;
    final number = formatCardNumber(card.number);
    _number.text = number;
    c.setCardNumber(number);
    final exp = card.expiry;
    if (exp != null) {
      final formatted = formatExpiry(exp);
      _expiry.text = formatted;
      c.setExpiry(formatted);
    }
  }

  /// The way to the discounts, the applied one, or why this card cannot use it.
  List<Widget> _discount() {
    final currency = c.request.currency;
    final offer = c.offer;
    final onRemove = c.discountBusy ? null : c.removeDiscount;
    final Widget strip;
    if (offer == null) {
      if (!c.discountsOffered) return const [];
      strip = DiscountsLink(onPressed: c.openDiscounts);
    } else if (c.cardMatch == DiscountCardMatch.mismatch) {
      strip = DiscountNotice(
        key: const ValueKey('mismatch'),
        title: "This card isn't in the offer",
        message:
            'Use a ${offer.bankName} ${offer.cardLabel}, or pay the full '
            'price with this one.',
        action:
            c.resettingDiscount
                ? 'Removing discount…'
                : 'Remove discount and pay '
                    '${formatMoney(c.fullAmountMinor, currency)}',
        onAction: onRemove,
      );
    } else {
      strip = AppliedDiscountStrip(
        discount: offer,
        percent: c.discountPercentLabel,
        savedLabel: formatMoney(c.savedMinor, currency),
        matches: c.cardMatch == DiscountCardMatch.matches,
        removing: c.resettingDiscount,
        onRemove: onRemove,
      );
    }
    return [
      const SizedBox(height: 14),
      strip,
      if (c.discountProblem case final problem?) ...[
        const SizedBox(height: 10),
        DiscountNotice(
          key: const ValueKey('problem'),
          title: discountProblemTitle(problem),
          message: 'Check your connection, then try removing it again.',
        ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final t = OnepayTokens.of(context);
    final amount = formatMoney(c.payableMinor, c.request.currency);
    return ScreenIn(
      child: ScrollableBody(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Semantics(
                header: true,
                child: Text('Card details', style: t.title),
              ),
              if (c.config.onScanCard != null)
                TextActionButton(
                  label: 'Scan card',
                  onPressed: _scan,
                  color: t.green,
                  height: 44,
                ),
            ],
          ),
          const SizedBox(height: 14),
          AutofillGroup(
            child: CardFieldGroup(
              number: _number,
              expiry: _expiry,
              cvv: _cvv,
              name: _name,
              brand: c.brand,
              onNumber: c.setCardNumber,
              onExpiry: c.setExpiry,
              onCvv: c.setCvv,
              onName: c.setHolderName,
            ),
          ),
          ..._discount(),
          if (c.config.allowCardSaving) ...[
            const SizedBox(height: 14),
            SaveCardToggle(value: c.saveCard, onToggle: c.toggleSaveCard),
          ],
          const Spacer(),
          const SizedBox(height: 14),
          PayButton(
            label: 'Pay $amount',
            leading: OnepayIcon(OnepayGlyph.lock, color: Colors.white),
            onPressed: c.canPayCard ? c.submitCard : null,
          ),
          const SizedBox(height: 14),
          Text(
            'Your bank may ask you to confirm this payment next.',
            textAlign: TextAlign.center,
            style: t.caption,
          ),
          const SizedBox(height: 4),
        ],
      ),
    );
  }
}
