import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../api/models.dart';
import '../../theme/onepay_motion.dart';
import '../../theme/onepay_tokens.dart';
import '../../util/card_input.dart';
import 'assets.dart';
import 'discount_widgets.dart';
import 'motion_widgets.dart';
import 'onepay_icon.dart';

/// Merchant + amount card pinned through the journey.
///
/// Full (methods screen): merchant and order on top, a divider, then
/// "Total to pay" with the currency and an amount whose size steps down as the
/// number gets longer. Compact (later steps): merchant with the amount below.
class AmountChip extends StatelessWidget {
  const AmountChip({
    required this.request,
    required this.compact,
    this.amountMinor,
    this.fullAmountMinor,
    this.discountPercent,
    super.key,
  });

  final PaymentRequest request;
  final bool compact;

  /// The total to pay; defaults to the request's amount.
  final int? amountMinor;

  /// The price before the discount, struck through next to the total.
  final int? fullAmountMinor;

  /// "15" while a discount is applied, else null. Compact layout only.
  final String? discountPercent;

  /// 30 px up to 8 digits, 26 px up to 10, 22 px beyond, so large amounts
  /// stay on one line.
  static double amountFontSize(String amountNumber) {
    final digits = amountNumber.replaceAll(RegExp(r'[^0-9]'), '').length;
    return digits <= 8 ? 30 : (digits <= 10 ? 26 : 22);
  }

  @override
  Widget build(BuildContext context) {
    final t = OnepayTokens.of(context);
    final m = OnepayMotion.of(context);
    final total = amountMinor ?? request.amountMinor;
    final full = fullAmountMinor ?? request.amountMinor;
    final percent = compact ? discountPercent : null;
    final number = formatAmount(total);
    final label = '${request.currency} $number';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
      child: Entrance(
        duration: m.chipIn,
        delay: m.chipDelay,
        dy: 10,
        fromScale: 0.98,
        child: Semantics(
          container: true,
          label:
              percent == null
                  ? 'Paying ${request.merchantName}, $label'
                  : 'Paying ${request.merchantName}, $label, $percent% off '
                      '${formatMoney(full, request.currency)}',
          child: ExcludeSemantics(
            child: AnimatedContainer(
              duration: m.chipPadding,
              curve: Curves.ease,
              padding:
                  compact
                      ? const EdgeInsets.symmetric(horizontal: 14, vertical: 10)
                      : const EdgeInsets.fromLTRB(16, 14, 16, 16),
              decoration: BoxDecoration(
                color: t.pine,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: t.chipIconBg,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          request.initials,
                          style: t.text(
                            15,
                            weight: FontWeight.w700,
                            color: t.chipIconFg,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Paying ${request.merchantName}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              softWrap: false,
                              style: t.text(13, color: t.chipSub, height: 1.25),
                            ),
                            if (compact)
                              Wrap(
                                spacing: 8,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  RollingAmount(
                                    amountMinor: total,
                                    currency: request.currency,
                                    style: t.amountCompact,
                                  ),
                                  if (percent != null)
                                    StrikeText(
                                      formatAmount(full),
                                      style: t.text(
                                        13,
                                        color: t.chipSub,
                                        height: 1.25,
                                      ),
                                    ),
                                ],
                              )
                            else
                              Text(
                                'Order ${request.orderId}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                softWrap: false,
                                style: t.text(
                                  12,
                                  color: t.chipSub,
                                  height: 1.25,
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (percent != null) ...[
                        const SizedBox(width: 12),
                        DiscountBadge('$percent% off'),
                      ],
                    ],
                  ),
                  if (!compact) ...[
                    const SizedBox(height: 12),
                    Container(height: 1, color: const Color(0x1FFFFFFF)),
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          'Total to pay',
                          style: t.text(13, color: t.chipSub),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: '${request.currency} ',
                                  style: t.text(
                                    15,
                                    weight: FontWeight.w500,
                                    color: t.chipSub,
                                  ),
                                ),
                                TextSpan(
                                  text: number,
                                  style: t.text(
                                    amountFontSize(number),
                                    weight: FontWeight.w600,
                                    color: t.chipText,
                                    tracking: -0.02,
                                    height: 1.05,
                                  ),
                                ),
                              ],
                            ),
                            textAlign: TextAlign.right,
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Primary green button (54 high, radius 16). Disabled: 45% opacity.
class PayButton extends StatelessWidget {
  const PayButton({
    required this.label,
    required this.onPressed,
    this.leading,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final t = OnepayTokens.of(context);
    final m = OnepayMotion.of(context);
    final enabled = onPressed != null;
    return AnimatedOpacity(
      opacity: enabled ? 1 : 0.45,
      duration: m.fade,
      child: Pressable(
        onPressed: onPressed,
        pressedScale: 0.98,
        semanticLabel: label,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          height: 54,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: t.green,
            borderRadius: BorderRadius.circular(16),
          ),
          child: ExcludeSemantics(
            // A long merchant name or amount shrinks; it is never cut off.
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (leading != null) ...[leading!, const SizedBox(width: 8)],
                  Text(label, style: t.button),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Bordered secondary button (row background, 1 px line).
class OutlineButtonX extends StatelessWidget {
  const OutlineButtonX({
    required this.label,
    required this.onPressed,
    this.height = 48,
    this.radius = 14,
    this.leading,
    this.fontSize = 15,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final double height;
  final double radius;
  final double fontSize;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final t = OnepayTokens.of(context);
    return Pressable(
      onPressed: onPressed,
      pressedScale: 0.98,
      semanticLabel: label,
      borderRadius: BorderRadius.circular(radius),
      child: Container(
        height: height,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: t.row,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: t.line),
        ),
        child: ExcludeSemantics(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (leading != null) ...[leading!, const SizedBox(width: 8)],
              Text(label, style: t.text(fontSize, weight: FontWeight.w600)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Text-only button (Cancel, Use a different method, Scan card).
class TextActionButton extends StatelessWidget {
  const TextActionButton({
    required this.label,
    required this.onPressed,
    this.color,
    this.height = 44,
    this.size = 14,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final Color? color;
  final double height;
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = OnepayTokens.of(context);
    return Pressable(
      onPressed: onPressed,
      pressedScale: 0.98,
      semanticLabel: label,
      child: Container(
        height: height,
        alignment: Alignment.center,
        child: ExcludeSemantics(
          child: Text(
            label,
            style: t.text(
              size,
              weight: FontWeight.w600,
              color: color ?? t.ink2,
            ),
          ),
        ),
      ),
    );
  }
}

/// Round 32 px button in the sheet header (close / back).
class CircleIconButton extends StatelessWidget {
  const CircleIconButton({
    required this.glyph,
    required this.label,
    required this.onPressed,
    super.key,
  });

  final OnepayGlyph glyph;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final t = OnepayTokens.of(context);
    // 32 px visual, 44 px touch target.
    return Pressable(
      onPressed: onPressed,
      semanticLabel: label,
      pressedScale: 0.94,
      borderRadius: BorderRadius.circular(22),
      child: SizedBox(
        width: 44,
        height: 44,
        child: Center(
          child: Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(color: t.line2, shape: BoxShape.circle),
            alignment: Alignment.center,
            child: OnepayIcon(glyph, color: t.ink2),
          ),
        ),
      ),
    );
  }
}

/// The 66 px "Debit or credit card" row.
class MethodRow extends StatelessWidget {
  const MethodRow({
    required this.title,
    required this.brands,
    required this.onPressed,
    this.attachedBelow = false,
    super.key,
  });

  final String title;

  /// Card networks shown as logos under the title.
  final List<CardBrand> brands;
  final VoidCallback onPressed;

  /// Square bottom corners, for a strip attached under the row.
  final bool attachedBelow;

  @override
  Widget build(BuildContext context) {
    final t = OnepayTokens.of(context);
    final radius =
        attachedBelow
            ? const BorderRadius.vertical(top: Radius.circular(16))
            : BorderRadius.circular(16);
    return Pressable(
      onPressed: onPressed,
      semanticLabel: '$title. ${brands.map((b) => b.label).join(', ')}',
      borderRadius: radius,
      child: Container(
        // Grows with large text instead of overflowing.
        constraints: const BoxConstraints(minHeight: 66),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: t.row,
          borderRadius: radius,
          border: Border.all(color: t.line),
        ),
        child: ExcludeSemantics(
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: t.mint,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: OnepayIcon(OnepayGlyph.card, color: t.green),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: t.rowTitle),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: [
                        for (final brand in brands)
                          _BrandMark(brand: brand, height: 20),
                      ],
                    ),
                  ],
                ),
              ),
              OnepayIcon(OnepayGlyph.chevron, color: t.ink3),
            ],
          ),
        ),
      ),
    );
  }
}

/// Square wallet mark: shows the supplied logo or the letter placeholder.
class WalletMark extends StatelessWidget {
  const WalletMark({
    required this.wallet,
    required this.size,
    required this.radius,
    required this.fontSize,
    super.key,
  });

  final WalletProvider wallet;
  final double size;
  final double radius;
  final double fontSize;

  Widget _letter() => Text(
    wallet.mark,
    style: TextStyle(
      fontFamily: OnepayTokens.fontFamily,
      package: OnepayTokens.fontPackage,
      fontSize: fontSize,
      fontWeight: FontWeight.w700,
      fontVariations: const [FontVariation('wght', 700)],
      color: wallet.foreground,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final logo = wallet.logoAsset;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          // The logo fills the box; the brand color only shows for the letter
          // fallback (logos with rounded, transparent corners stay clean).
          color: logo == null ? wallet.background : null,
          borderRadius: BorderRadius.circular(radius),
        ),
        child:
            logo != null
                ? Image.asset(
                  logo,
                  package: wallet.logoPackage,
                  width: size,
                  height: size,
                  fit: BoxFit.cover,
                  filterQuality: FilterQuality.medium,
                  errorBuilder:
                      (_, __, ___) => ColoredBox(
                        color: wallet.background,
                        child: Center(child: _letter()),
                      ),
                )
                : _letter(),
      ),
    );
  }
}

/// 84 px wallet tile in the 3-up grid.
class WalletTile extends StatelessWidget {
  const WalletTile({required this.wallet, required this.onPressed, super.key});

  final WalletProvider wallet;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final t = OnepayTokens.of(context);
    return Pressable(
      onPressed: onPressed,
      pressedScale: 0.96,
      semanticLabel: 'Pay with ${wallet.name}',
      borderRadius: BorderRadius.circular(16),
      child: Container(
        height: 84,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: t.row,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: t.line),
        ),
        child: ExcludeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              WalletMark(wallet: wallet, size: 28, radius: 9, fontSize: 13),
              Text(
                wallet.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.text(14, weight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Black native-wallet button: wallet icon, then "Buy with {label}".
class NativeWalletButton extends StatelessWidget {
  const NativeWalletButton({
    required this.label,
    required this.onPressed,
    this.iconAsset,
    this.child,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;

  /// Icon shown in front of the text. Defaults to the Google Pay mark when
  /// [label] is "Google Pay".
  final String? iconAsset;

  /// Replaces the whole content (e.g. an official branded button).
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final t = OnepayTokens.of(context);
    final icon =
        iconAsset ?? (label == 'Google Pay' ? OnepayAssets.googlePay : null);
    return Pressable(
      onPressed: onPressed,
      pressedScale: 0.98,
      semanticLabel: 'Buy with $label',
      borderRadius: BorderRadius.circular(14),
      child: Container(
        height: 52,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.black,
          borderRadius: BorderRadius.circular(14),
        ),
        child: ExcludeSemantics(
          child:
              child ??
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Image.asset(
                      icon,
                      package: OnepayAssets.package,
                      height: 22,
                      filterQuality: FilterQuality.medium,
                    ),
                    const SizedBox(width: 10),
                  ],
                  Text(
                    'Buy with',
                    style: t.text(
                      15,
                      weight: FontWeight.w500,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    label.replaceAll(' ', ' '),
                    style: t.text(
                      16,
                      weight: FontWeight.w700,
                      color: Colors.white,
                      tracking: 0.01,
                    ),
                  ),
                ],
              ),
        ),
      ),
    );
  }
}

/// "or pay with" divider.
class OrDivider extends StatelessWidget {
  const OrDivider({super.key});

  @override
  Widget build(BuildContext context) {
    final t = OnepayTokens.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(child: Container(height: 1, color: t.line)),
          const SizedBox(width: 12),
          Text('or pay with', style: t.text(13, color: t.ink3)),
          const SizedBox(width: 12),
          Expanded(child: Container(height: 1, color: t.line)),
        ],
      ),
    );
  }
}

/// Card network mark shown after the first digit.
class BrandBadge extends StatelessWidget {
  const BrandBadge({required this.brand, super.key});

  final CardBrand brand;

  @override
  Widget build(BuildContext context) {
    final m = OnepayMotion.of(context);
    return Entrance(
      duration: m.brandIn,
      fromScale: 0.6,
      child: Semantics(
        label: brand.label,
        image: true,
        child: ExcludeSemantics(child: _BrandMark(brand: brand, height: 30)),
      ),
    );
  }
}

/// A card network's logo, [height] tall. Bare marks (Visa, Mastercard) sit on
/// a small white tile so they stay legible in dark mode; Discover and Diners
/// Club already ship as filled artwork.
class _BrandMark extends StatelessWidget {
  const _BrandMark({required this.brand, required this.height});

  final CardBrand brand;
  final double height;

  bool get _framed => switch (brand) {
    CardBrand.visa || CardBrand.amex || CardBrand.mastercard => true,
    CardBrand.diners || CardBrand.discover => false,
  };

  @override
  Widget build(BuildContext context) {
    final t = OnepayTokens.of(context);
    final asset = OnepayAssets.cardBrand(brand);
    if (!_framed) {
      return SvgPicture.asset(
        asset,
        package: OnepayAssets.package,
        height: height,
        fit: BoxFit.contain,
      );
    }
    final width = height * 46 / 30;
    return Container(
      width: width,
      height: height,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(height / 6),
        border: Border.all(color: t.line),
      ),
      child: SvgPicture.asset(
        asset,
        package: OnepayAssets.package,
        width: width * 36 / 46,
        height: height * 2 / 3,
        fit: BoxFit.contain,
      ),
    );
  }
}

/// One bordered group: card number / (expiry | cvv) / name, 54 high rows.
class CardFieldGroup extends StatelessWidget {
  const CardFieldGroup({
    required this.number,
    required this.expiry,
    required this.cvv,
    required this.name,
    required this.brand,
    required this.onNumber,
    required this.onExpiry,
    required this.onCvv,
    required this.onName,
    super.key,
  });

  final TextEditingController number;
  final TextEditingController expiry;
  final TextEditingController cvv;
  final TextEditingController name;
  final CardBrand? brand;
  final ValueChanged<String> onNumber;
  final ValueChanged<String> onExpiry;
  final ValueChanged<String> onCvv;
  final ValueChanged<String> onName;

  @override
  Widget build(BuildContext context) {
    final t = OnepayTokens.of(context);
    final divider = BorderSide(color: t.line);
    return Container(
      decoration: BoxDecoration(
        color: t.row,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: t.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          _Row(
            border: Border(bottom: divider),
            child: Row(
              children: [
                Expanded(
                  child: _Field(
                    controller: number,
                    label: 'Card number',
                    hint: 'Card number',
                    keyboardType: TextInputType.number,
                    autofill: AutofillHints.creditCardNumber,
                    formatter: FormatterFor(formatCardNumber),
                    onChanged: onNumber,
                    tracking: 0.04,
                    action: TextInputAction.next,
                  ),
                ),
                if (brand != null) BrandBadge(brand: brand!),
              ],
            ),
          ),
          Row(
            children: [
              Expanded(
                child: _Row(
                  border: Border(right: divider),
                  child: _Field(
                    controller: expiry,
                    label: 'Expiry date',
                    hint: 'MM / YY',
                    keyboardType: TextInputType.number,
                    autofill: AutofillHints.creditCardExpirationDate,
                    formatter: FormatterFor(formatExpiry),
                    onChanged: onExpiry,
                    action: TextInputAction.next,
                  ),
                ),
              ),
              Expanded(
                child: _Row(
                  child: Row(
                    children: [
                      Expanded(
                        child: _Field(
                          controller: cvv,
                          label: 'Security code',
                          hint: 'CVV',
                          keyboardType: TextInputType.number,
                          autofill: AutofillHints.creditCardSecurityCode,
                          formatter: FormatterFor((v) {
                            final d = digitsOnly(v);
                            return d.length > 4 ? d.substring(0, 4) : d;
                          }),
                          onChanged: onCvv,
                          obscure: true,
                          action: TextInputAction.next,
                        ),
                      ),
                      const SizedBox(width: 8),
                      OnepayIcon(OnepayGlyph.cvv, color: t.ink3),
                    ],
                  ),
                ),
              ),
            ],
          ),
          _Row(
            border: Border(top: divider),
            child: _Field(
              controller: name,
              label: 'Name on card',
              hint: 'Name on card',
              keyboardType: TextInputType.name,
              autofill: AutofillHints.creditCardName,
              capitalization: TextCapitalization.words,
              onChanged: onName,
              action: TextInputAction.done,
            ),
          ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.child, this.border});

  final Widget child;
  final Border? border;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 54,
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(border: border),
      child: child,
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({
    required this.controller,
    required this.label,
    required this.hint,
    required this.onChanged,
    this.keyboardType,
    this.autofill,
    this.formatter,
    this.tracking = 0,
    this.obscure = false,
    this.capitalization = TextCapitalization.none,
    this.action,
  });

  final TextEditingController controller;
  final String label;
  final String hint;
  final ValueChanged<String> onChanged;
  final TextInputType? keyboardType;
  final String? autofill;
  final TextInputFormatter? formatter;
  final double tracking;
  final bool obscure;
  final TextCapitalization capitalization;
  final TextInputAction? action;

  @override
  Widget build(BuildContext context) {
    final t = OnepayTokens.of(context);
    return Semantics(
      label: label,
      textField: true,
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        keyboardType: keyboardType,
        textInputAction: action,
        textCapitalization: capitalization,
        autofillHints: autofill == null ? null : [autofill!],
        inputFormatters: formatter == null ? null : [formatter!],
        obscureText: obscure,
        enableSuggestions: false,
        autocorrect: false,
        cursorColor: t.leaf,
        style: t.input.copyWith(letterSpacing: 17 * tracking),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: t.input.copyWith(
            color: t.ink3,
            letterSpacing: 17 * tracking,
          ),
          isCollapsed: true,
          border: InputBorder.none,
          contentPadding: EdgeInsets.zero,
          semanticCounterText: null,
        ),
      ),
    );
  }
}

/// Phone field with the +94 prefix (wallet screen).
class PhoneField extends StatelessWidget {
  const PhoneField({
    required this.controller,
    required this.onChanged,
    this.enabled = true,
    super.key,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final t = OnepayTokens.of(context);
    return Container(
      height: 56,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: t.row,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: t.line),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.only(right: 10),
            decoration: BoxDecoration(
              border: Border(right: BorderSide(color: t.line)),
            ),
            child: Text('+94', style: t.input.copyWith(color: t.ink2)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Semantics(
              label: 'Mobile number registered with the wallet',
              textField: true,
              child: TextField(
                controller: controller,
                onChanged: onChanged,
                readOnly: !enabled,
                keyboardType: TextInputType.phone,
                autofillHints: const [AutofillHints.telephoneNumberNational],
                inputFormatters: [FormatterFor(formatPhone)],
                cursorColor: t.leaf,
                style: t.input.copyWith(letterSpacing: 17 * 0.04),
                decoration: InputDecoration(
                  hintText: '7X XXX XXXX',
                  hintStyle: t.input.copyWith(
                    color: t.ink3,
                    letterSpacing: 17 * 0.04,
                  ),
                  isCollapsed: true,
                  border: InputBorder.none,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Save this card with Onepay" switch row.
class SaveCardToggle extends StatelessWidget {
  const SaveCardToggle({
    required this.value,
    required this.onToggle,
    super.key,
  });

  final bool value;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final t = OnepayTokens.of(context);
    final m = OnepayMotion.of(context);
    return Semantics(
      toggled: value,
      container: true,
      child: Pressable(
        onPressed: onToggle,
        pressedScale: 0.99,
        semanticLabel: 'Save this card with Onepay',
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
          child: ExcludeSemantics(
            child: Row(
              children: [
                AnimatedContainer(
                  duration: m.toggle,
                  width: 44,
                  height: 26,
                  decoration: BoxDecoration(
                    color: value ? t.green : t.toggleOff,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: AnimatedAlign(
                    duration: m.toggle,
                    curve: OnepayMotion.curve,
                    alignment:
                        value ? Alignment.centerRight : Alignment.centerLeft,
                    child: Container(
                      width: 20,
                      height: 20,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: Color(0x40000000),
                            blurRadius: 3,
                            offset: Offset(0, 1),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Save this card with Onepay',
                        style: t.text(15, weight: FontWeight.w500),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        'Pay faster next time, here and at other Onepay merchants',
                        style: t.support,
                      ),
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

/// "Secured by onepay · PCI DSS" footer.
class TrustFooter extends StatelessWidget {
  const TrustFooter({super.key});

  @override
  Widget build(BuildContext context) {
    final t = OnepayTokens.of(context);
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 10, 16, bottom > 24 ? bottom : 24),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          OnepayIcon(OnepayGlyph.shield, color: t.ink3),
          const SizedBox(width: 8),
          Text.rich(
            TextSpan(
              style: t.caption,
              children: [
                const TextSpan(text: 'Secured by '),
                TextSpan(
                  text: 'onepay',
                  style: t.text(12, weight: FontWeight.w700, color: t.green),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            width: 3,
            height: 3,
            decoration: BoxDecoration(color: t.line, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Text('PCI DSS', style: t.caption),
        ],
      ),
    );
  }
}
