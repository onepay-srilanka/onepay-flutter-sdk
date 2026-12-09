import 'package:flutter/material.dart';

import '../../api/discount.dart';
import '../../theme/onepay_motion.dart';
import '../../theme/onepay_tokens.dart';
import '../../util/card_input.dart';
import 'motion_widgets.dart';
import 'onepay_icon.dart';

/// Text whose strike line draws across it (400 ms after a short pause).
class StrikeText extends StatelessWidget {
  const StrikeText(this.text, {required this.style, super.key});

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final m = OnepayMotion.of(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: m.strike,
      curve: const Interval(
        OnepayMotion.discountPause / 650,
        1,
        curve: OnepayMotion.curve,
      ),
      builder:
          (context, v, child) => CustomPaint(
            foregroundPainter: _StrikePainter(v, style.color ?? Colors.white),
            child: child,
          ),
      child: Text(text, style: style, softWrap: false),
    );
  }
}

class _StrikePainter extends CustomPainter {
  _StrikePainter(this.progress, this.color);

  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Rect.fromLTWH(0, size.height * 0.54, size.width * progress, 1.5),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_StrikePainter old) =>
      old.progress != progress || old.color != color;
}

/// The total, counting from its old value to the new one when it changes
/// (500 ms after a short pause).
class RollingAmount extends StatelessWidget {
  const RollingAmount({
    required this.amountMinor,
    required this.currency,
    required this.style,
    super.key,
  });

  final int amountMinor;
  final String currency;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(end: amountMinor.toDouble()),
      duration: OnepayMotion.of(context).amountRoll,
      curve: const Interval(
        OnepayMotion.discountPause / 750,
        1,
        curve: Curves.easeOutCubic,
      ),
      builder:
          (context, v, _) =>
              Text(formatMoney(v.round(), currency), style: style),
    );
  }
}

/// Pill on pine ("15% off", "You saved LKR 303.00") that scales in last.
class DiscountBadge extends StatelessWidget {
  const DiscountBadge(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    final t = OnepayTokens.of(context);
    final m = OnepayMotion.of(context);
    return Entrance(
      duration: m.brandIn,
      delay: m.badgeDelay,
      fromScale: 0.6,
      child: Container(
        constraints: const BoxConstraints(minHeight: 26),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: t.chipIconBg,
          borderRadius: BorderRadius.circular(13),
        ),
        child: Text(
          label,
          style: t.text(13, weight: FontWeight.w600, color: t.chipIconFg),
        ),
      ),
    );
  }
}

/// "Card discounts available" on mint: attached under the card row on the
/// payment options ([attached]), or on its own on the card form.
class DiscountsLink extends StatelessWidget {
  const DiscountsLink({
    required this.onPressed,
    this.topPercent,
    this.attached = false,
    super.key,
  });

  final VoidCallback onPressed;

  /// Shown as "Up to 15% off" once the discounts are loaded.
  final String? topPercent;
  final bool attached;

  @override
  Widget build(BuildContext context) {
    final t = OnepayTokens.of(context);
    final m = OnepayMotion.of(context);
    final top = topPercent;
    final outer =
        attached
            ? const BorderRadius.vertical(bottom: Radius.circular(16))
            : BorderRadius.circular(16);
    return Pressable(
      onPressed: onPressed,
      semanticLabel:
          top == null
              ? 'Card discounts available'
              : 'Card discounts available, up to $top% off',
      borderRadius: outer,
      child: Container(
        height: 48,
        // A 1 px line without a top edge when attached: the row above has one.
        padding: EdgeInsets.fromLTRB(1, attached ? 0 : 1, 1, 1),
        decoration: BoxDecoration(
          color: attached ? t.line : t.mintBorder,
          borderRadius: outer,
        ),
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: attached ? 15 : 13),
          decoration: BoxDecoration(
            color: t.mint,
            borderRadius:
                attached
                    ? const BorderRadius.vertical(bottom: Radius.circular(15))
                    : BorderRadius.circular(15),
          ),
          child: ExcludeSemantics(
            child: Row(
              children: [
                OnepayIcon(OnepayGlyph.tag, color: t.save),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Card discounts available',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.text(14, weight: FontWeight.w600, color: t.save),
                  ),
                ),
                if (top != null) ...[
                  const SizedBox(width: 10),
                  Entrance(
                    duration: m.brandIn,
                    delay: m.badgeDelay,
                    fromScale: 0.6,
                    child: Text(
                      'Up to $top% off',
                      style: t.text(13, color: t.save),
                    ),
                  ),
                ],
                const SizedBox(width: 10),
                OnepayIcon(OnepayGlyph.chevron, color: t.save),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The bank's logo, or its initials when it has none (or it does not load).
class BankMark extends StatelessWidget {
  const BankMark({
    required this.discount,
    required this.size,
    required this.radius,
    required this.fontSize,
    super.key,
  });

  final CardDiscount discount;
  final double size;
  final double radius;
  final double fontSize;

  static const _colors = [
    Color(0xFF1D3B8B),
    Color(0xFF0F6E7C),
    Color(0xFF7A3B52),
    Color(0xFF5B4B9A),
  ];

  @override
  Widget build(BuildContext context) {
    final t = OnepayTokens.of(context);
    final logo = discount.bankLogo;
    final initials = ColoredBox(
      color: _colors[discount.bankId.abs() % _colors.length],
      child: Center(
        child: Text(
          discount.initials,
          style: t.text(fontSize, weight: FontWeight.w700, color: Colors.white),
        ),
      ),
    );
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: SizedBox.square(
          dimension: size,
          child:
              logo == null
                  ? initials
                  : Image.network(
                    logo.toString(),
                    fit: BoxFit.contain,
                    filterQuality: FilterQuality.medium,
                    errorBuilder: (_, __, ___) => initials,
                    frameBuilder:
                        (_, child, frame, sync) =>
                            frame == null && !sync
                                ? initials
                                // Logos are drawn for a white ground.
                                : ColoredBox(color: Colors.white, child: child),
                  ),
        ),
      ),
    );
  }
}

/// One bank offer: who, which card, how much off and what to pay.
class DiscountRow extends StatelessWidget {
  const DiscountRow({
    required this.discount,
    required this.currency,
    required this.applied,
    required this.busy,
    required this.onPressed,
    super.key,
  });

  final CardDiscount discount;
  final String currency;
  final bool applied;

  /// Shows a ring while this offer is being applied.
  final bool busy;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final t = OnepayTokens.of(context);
    final d = discount;
    final price = formatAmount(d.amountAfterMinor);
    return Semantics(
      selected: applied,
      child: Pressable(
        onPressed: onPressed,
        semanticLabel:
            '${d.bankName}, ${d.cardLabel}, ${d.percentLabel}% off, '
            '${applied ? 'applied' : 'pay $currency $price'}',
        borderRadius: BorderRadius.circular(16),
        child: Container(
          constraints: const BoxConstraints(minHeight: 72),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: applied ? t.mint : t.row,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: applied ? t.green : t.line),
          ),
          child: ExcludeSemantics(
            child: Row(
              children: [
                BankMark(discount: d, size: 40, radius: 12, fontSize: 14),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        d.bankName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.rowTitle,
                      ),
                      const SizedBox(height: 2),
                      Text(d.cardLabel, style: t.support),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                if (busy)
                  const OnepaySpinner(size: 24, stroke: 2.5)
                else
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '${d.percentLabel}% off',
                        style: t.rowTitle.copyWith(color: t.save),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        applied ? 'Applied' : 'Pay $price',
                        style: t.support,
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Amber note: something about the discount (or a wallet request that was not
/// sent) needs attention, but no payment failed. [action] adds a text button under the message.
class DiscountNotice extends StatelessWidget {
  const DiscountNotice({
    required this.title,
    required this.message,
    this.action,
    this.onAction,
    super.key,
  });

  final String title;
  final String message;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final t = OnepayTokens.of(context);
    final m = OnepayMotion.of(context);
    final label = action;
    return Entrance(
      duration: m.screenIn,
      dy: OnepayMotion.screenLift,
      child: Container(
        padding: EdgeInsets.fromLTRB(12, 12, 12, label == null ? 12 : 4),
        decoration: BoxDecoration(
          color: t.amberBg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: t.amberBorder),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(
              child: Entrance(
                duration: m.brandIn,
                fromScale: 0.6,
                child: Container(
                  width: 22,
                  height: 22,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: t.amber,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    '!',
                    style: t.text(
                      13,
                      weight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    container: true,
                    liveRegion: true,
                    label: '$title. $message',
                    child: ExcludeSemantics(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: t.text(15, weight: FontWeight.w600),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            message,
                            style: t.support.copyWith(height: 1.45),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (label != null) _DiscountAction(label, onAction),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Text button in the saving color, 44 px high, aligned to its text.
class _DiscountAction extends StatelessWidget {
  const _DiscountAction(this.label, this.onPressed);

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final t = OnepayTokens.of(context);
    return Pressable(
      onPressed: onPressed,
      pressedScale: 0.98,
      semanticLabel: label,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Align(
          alignment: Alignment.centerLeft,
          widthFactor: 1,
          heightFactor: 1,
          child: ExcludeSemantics(
            child: Text(
              label,
              style: t.text(14, weight: FontWeight.w600, color: t.save),
            ),
          ),
        ),
      ),
    );
  }
}

/// The applied discount on the card form. Its mark turns into a drawn tick
/// once the typed card fits the offer.
class AppliedDiscountStrip extends StatelessWidget {
  const AppliedDiscountStrip({
    required this.discount,
    required this.percent,
    required this.savedLabel,
    required this.matches,
    required this.removing,
    required this.onRemove,
    super.key,
  });

  final CardDiscount discount;
  final String percent;

  /// "LKR 303.00".
  final String savedLabel;
  final bool matches;
  final bool removing;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final t = OnepayTokens.of(context);
    final m = OnepayMotion.of(context);
    final title =
        matches
            ? 'Your card qualifies'
            : '$percent% off with ${discount.bankName}';
    final text =
        matches ? 'You save $savedLabel' : 'Enter your ${discount.cardLabel}';
    return Entrance(
      duration: m.screenIn,
      dy: OnepayMotion.screenLift,
      child: Container(
        constraints: const BoxConstraints(minHeight: 60),
        padding: const EdgeInsets.fromLTRB(12, 7, 4, 7),
        decoration: BoxDecoration(
          color: t.mint,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: t.mintBorder),
        ),
        child: Row(
          children: [
            if (matches)
              Entrance(
                key: const ValueKey('match'),
                duration: m.brandIn,
                fromScale: 0.6,
                child: Container(
                  width: 34,
                  height: 34,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: t.green,
                    shape: BoxShape.circle,
                  ),
                  child: const AnimatedTick(size: 20),
                ),
              )
            else
              BankMark(discount: discount, size: 34, radius: 10, fontSize: 13),
            const SizedBox(width: 10),
            Expanded(
              child: Semantics(
                container: true,
                liveRegion: true,
                label: '$title. $text',
                child: ExcludeSemantics(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.text(15, weight: FontWeight.w600),
                      ),
                      const SizedBox(height: 1),
                      Text(text, style: t.support),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: _DiscountAction(
                removing ? 'Removing…' : 'Remove',
                onRemove,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
