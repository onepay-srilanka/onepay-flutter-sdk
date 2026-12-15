import 'package:flutter/material.dart';

import 'api/models.dart';
import 'api/onepay_config.dart';
import 'controller/payment_controller.dart';
import 'theme/onepay_motion.dart';
import 'theme/onepay_tokens.dart';
import 'ui/sheet/onepay_sheet.dart';

/// Entry point of the SDK.
abstract final class OnepayIpg {
  /// Shows the Onepay payment sheet and resolves with the outcome once the
  /// customer closes it.
  ///
  /// ```dart
  /// final result = await OnepayIpg.pay(
  ///   context,
  ///   request: const PaymentRequest(
  ///     merchantName: 'OneTicket.lk',
  ///     orderId: 'OT-88213456',
  ///     amountMinor: 202010, // LKR 2,020.10
  ///     customer: CustomerInfo(
  ///       firstName: 'Nimal',
  ///       lastName: 'Perera',
  ///       phone: '+94771234567',
  ///       email: 'nimal@example.com',
  ///     ),
  ///     checkoutHash: hashFromYourServer,
  ///   ),
  ///   config: OnepayConfig(
  ///     environment: OnepayEnvironment.sandbox,
  ///     appId: myAppId,
  ///     appToken: myAppToken,
  ///     identityHash: myIdentityHash,
  ///   ),
  /// );
  /// ```
  static Future<PaymentResult> pay(
    BuildContext context, {
    required PaymentRequest request,
    required OnepayConfig config,
    bool useRootNavigator = true,
  }) async {
    final navigator = Navigator.of(context, rootNavigator: useRootNavigator);
    final theme = Theme.of(context);
    final tokens =
        config.tokens ??
        switch (config.themeMode) {
          OnepayThemeMode.light => OnepayTokens.light,
          OnepayThemeMode.dark => OnepayTokens.dark,
          OnepayThemeMode.system =>
            theme.extension<OnepayTokens>() ??
                (theme.brightness == Brightness.dark
                    ? OnepayTokens.dark
                    : OnepayTokens.light),
        };
    final themed = theme.copyWith(
      brightness: tokens.brightness,
      extensions: [
        ...theme.extensions.values.where((e) => e is! OnepayTokens),
        tokens,
      ],
    );

    final controller = PaymentController(request: request, config: config);
    final duration = OnepayMotion.of(context).sheetOpen;
    final route = RawDialogRoute<void>(
      barrierDismissible: false,
      barrierColor: null,
      transitionDuration: duration,
      // The sheet animates itself; no default fade.
      transitionBuilder: (context, animation, secondary, child) => child,
      pageBuilder:
          (context, animation, _) => Theme(
            data: themed,
            child: OnepaySheetHost(
              controller: controller,
              animation: animation,
            ),
          ),
    );

    // ignore: unawaited_futures
    controller.init();
    // ignore: unawaited_futures
    navigator.push<void>(route);
    final result = await controller.result;
    if (route.isActive) {
      if (route.isCurrent) {
        navigator.pop();
      } else {
        navigator.removeRoute(route);
      }
    }
    // Keep the controller alive until the exit transition has finished.
    await route.completed;
    controller.dispose();
    return result;
  }
}
