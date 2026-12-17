import 'package:flutter/material.dart';

import '../../controller/payment_controller.dart';
import '../../theme/onepay_tokens.dart';
import '../../util/card_input.dart';
import '../widgets/components.dart';
import '../widgets/discount_widgets.dart';
import '../widgets/motion_widgets.dart';
import 'screen_shell.dart';

class MethodsScreen extends StatelessWidget {
  const MethodsScreen({required this.controller, super.key});

  final PaymentController controller;

  @override
  Widget build(BuildContext context) {
    final t = OnepayTokens.of(context);
    final c = controller;
    final native = c.config.nativeWallet;
    if (c.loadState == LoadState.loading) {
      return ScreenIn(
        child: _MethodsSkeleton(
          showNative: native != null,
          walletCount: c.config.wallets.length,
        ),
      );
    }
    if (c.loadState == LoadState.error) {
      return ScreenIn(
        child: _LoadError(
          message:
              c.loadError?.userMessage ??
              'The payment service is unavailable. Please try again shortly.',
          onRetry: c.retryLoad,
        ),
      );
    }
    final methods = c.methods;
    if (methods.isEmpty) {
      return const ScreenIn(child: _NoMethods());
    }
    final showNative = native != null && c.nativeWalletShown;
    final showCard = methods.cardFlow != null;
    var i = 0;

    final wallets = methods.wallets;
    final rows = <Widget>[];
    for (var start = 0; start < wallets.length; start += 3) {
      final end = (start + 3).clamp(0, wallets.length);
      final slice = wallets.sublist(start, end);
      rows.add(
        Row(
          children: [
            for (var k = 0; k < 3; k++) ...[
              if (k > 0) const SizedBox(width: 10),
              Expanded(
                child:
                    k < slice.length
                        ? WalletTile(
                          wallet: slice[k],
                          onPressed: () => c.pickWallet(slice[k]),
                        )
                        : const SizedBox.shrink(),
              ),
            ],
          ],
        ),
      );
      if (end < wallets.length) rows.add(const SizedBox(height: 10));
    }

    return ScreenIn(
      child: ScrollableBody(
        children: [
          if (showNative) ...[
            StaggerRow(
              index: i++,
              child: NativeWalletButton(
                label: native.label,
                onPressed: c.busy ? null : c.payWithNativeWallet,
              ),
            ),
            if (showCard || wallets.isNotEmpty) ...[
              const SizedBox(height: 10),
              StaggerRow(index: i++, child: const OrDivider()),
              const SizedBox(height: 10),
            ],
          ],
          if (showCard)
            StaggerRow(
              index: i++,
              // Two ways to pay by card: full price, or with a bank discount.
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (methods.splitCard) ...[
                    MethodRow(
                      title: 'Visa or Mastercard',
                      brands: const [CardBrand.visa, CardBrand.mastercard],
                      onPressed: c.openHostedCard,
                    ),
                    const SizedBox(height: 10),
                    MethodRow(
                      title: 'American Express',
                      brands: const [
                        CardBrand.amex,
                        CardBrand.discover,
                        CardBrand.diners,
                      ],
                      onPressed: c.openCard,
                    ),
                  ] else
                    MethodRow(
                      title: 'Debit or credit card',
                      brands: const [
                        CardBrand.visa,
                        CardBrand.mastercard,
                        CardBrand.amex,
                        CardBrand.discover,
                        CardBrand.diners,
                      ],
                      onPressed: c.openCard,
                      attachedBelow: c.discountsOffered,
                    ),
                  if (c.discountsOffered)
                    DiscountsLink(
                      attached: true,
                      topPercent: c.topDiscountPercent,
                      onPressed: c.openDiscounts,
                    ),
                ],
              ),
            ),
          if (wallets.isNotEmpty) ...[
            if (showCard) const SizedBox(height: 10),
            StaggerRow(
              index: i++,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(2, 6, 2, 10),
                    child: Text('Wallets', style: t.support),
                  ),
                  ...rows,
                ],
              ),
            ),
          ],
          const Spacer(),
        ],
      ),
    );
  }
}

/// Placeholder with the same geometry as the loaded methods screen (52 px
/// native button, 66 px card row, 84 px wallet tiles), so the sheet does not
/// shift when the real rows arrive.
class _MethodsSkeleton extends StatelessWidget {
  const _MethodsSkeleton({required this.showNative, required this.walletCount});

  final bool showNative;
  final int walletCount;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      liveRegion: true,
      label: 'Loading payment options',
      child: ExcludeSemantics(
        child: ScrollableBody(
          children: [
            if (showNative) ...[
              const ShimmerBox(height: 52, radius: 14),
              const SizedBox(height: 10),
              const SizedBox(height: 24),
              const SizedBox(height: 10),
            ],
            const ShimmerBox(height: 66, radius: 16),
            if (walletCount > 0) ...[
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.fromLTRB(2, 6, 2, 10),
                child: const ShimmerBox(height: 14, widthFactor: 0.2),
              ),
              const Row(
                children: [
                  Expanded(child: ShimmerBox(height: 84, radius: 16)),
                  SizedBox(width: 10),
                  Expanded(child: ShimmerBox(height: 84, radius: 16)),
                  SizedBox(width: 10),
                  Expanded(child: ShimmerBox(height: 84, radius: 16)),
                ],
              ),
            ],
            const Spacer(),
          ],
        ),
      ),
    );
  }
}

/// Shown when the checkout could not be created or verified.
class _LoadError extends StatelessWidget {
  const _LoadError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final t = OnepayTokens.of(context);
    return ScrollableBody(
      children: [
        Semantics(
          container: true,
          liveRegion: true,
          label: "Couldn't load payment options. $message",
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
                          "Couldn't load payment options",
                          style: t.text(17, weight: FontWeight.w600),
                        ),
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
        const Spacer(),
        const SizedBox(height: 14),
        PayButton(label: 'Try again', onPressed: onRetry),
        const SizedBox(height: 2),
      ],
    );
  }
}

/// Shown when the backend enabled none of the methods this plugin supports.
class _NoMethods extends StatelessWidget {
  const _NoMethods();

  @override
  Widget build(BuildContext context) {
    final t = OnepayTokens.of(context);
    return ScrollableBody(
      children: [
        Semantics(
          container: true,
          liveRegion: true,
          label:
              'No payment methods available. This merchant has no payment '
              'method that works in this app.',
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: t.row,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: t.line),
            ),
            child: ExcludeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'No payment methods available',
                    style: t.text(17, weight: FontWeight.w600),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'This merchant has no payment method that works in this '
                    'app. Please contact the merchant.',
                    style: t.body,
                  ),
                ],
              ),
            ),
          ),
        ),
        const Spacer(),
      ],
    );
  }
}
