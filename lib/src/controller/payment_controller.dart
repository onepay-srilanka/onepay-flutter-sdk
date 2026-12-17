import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';

import '../api/card_route.dart';
import '../api/discount.dart';
import '../api/models.dart';
import '../api/onepay_api_exception.dart';
import '../api/onepay_client.dart';
import '../api/onepay_config.dart';
import '../api/payment_methods.dart';
import '../api/wallet_messages.dart';
import '../features.dart';
import '../platform/native_wallet.dart';
import '../util/card_input.dart';

/// Steps of the journey, in canvas order.
enum PaymentStep {
  methods,
  discounts,
  card,
  hosted,
  wallet,
  walletWait,
  processing,
  success,
  failed,
}

/// Progress of creating the checkout and loading the gateway's options.
enum LoadState { loading, ready, error }

/// Progress of loading the eligible card discounts.
enum DiscountsState { idle, loading, ready, error }

/// What the discounts step or the card step says went wrong.
enum DiscountProblem { notApplied, notRemoved }

/// Whether the backend holds a discount on this transaction.
enum _ServerDiscount {
  none,
  applied,

  /// A call ended without a clear answer. The total is not known, so nothing
  /// may be paid until a reset confirms it.
  unknown,
}

/// Drives the sheet. Holds no widgets; fully unit-testable.
class PaymentController extends ChangeNotifier {
  PaymentController({required this.request, required this.config});

  final PaymentRequest request;
  final OnepayConfig config;

  final Completer<PaymentResult> _result = Completer<PaymentResult>();

  /// Completes once when the sheet is dismissed.
  Future<PaymentResult> get result => _result.future;

  PaymentStep _step = PaymentStep.methods;
  PaymentStep get step => _step;

  // ---- Checkout loading -----------------------------------------------------
  LoadState _loadState = LoadState.loading;
  LoadState get loadState => _loadState;

  OnepayApiException? _loadError;

  /// Why loading failed; set while [loadState] is [LoadState.error].
  OnepayApiException? get loadError => _loadError;

  CheckoutTransaction? _transaction;

  /// The created checkout; set once [loadState] is [LoadState.ready].
  CheckoutTransaction? get transaction => _transaction;

  PaymentOptions? _options;

  /// What the gateway offers; set once [loadState] is [LoadState.ready].
  PaymentOptions? get paymentOptions => _options;

  bool get methodsReady => _loadState == LoadState.ready;

  PaymentMethods _methods = const PaymentMethods(
    cardFlow: null,
    wallets: [],
    googlePay: false,
  );

  /// The methods to offer, matched against the backend's provider keys. Empty
  /// until [loadState] is [LoadState.ready].
  PaymentMethods get methods => _methods;

  /// Whether the Google Pay / Apple Pay button is offered: enabled by the
  /// backend, configured by the host and ready on this device.
  bool get nativeWalletShown =>
      config.nativeWallet != null &&
      _nativeReady &&
      _methods.googlePay &&
      _googlePay != null;

  /// The Google Pay values for this checkout: Onepay's from the backend with
  /// the merchant's Google merchant id. Null when Google Pay can't be offered.
  GooglePaySetup? _googlePay;

  GooglePaySetup? _withMerchantId(GooglePaySetup? setup) {
    if (setup == null) return null;
    final id = config.googlePayMerchantId?.trim() ?? '';
    if (setup.production && id.isEmpty) {
      if (config.debugLogs) {
        debugPrint(
          '[OnepayIpg] Google Pay hidden: live payments need '
          'OnepayConfig.googlePayMerchantId.',
        );
      }
      return null;
    }
    return setup.withMerchantId(id.isEmpty ? null : id);
  }

  // ---- Form state (cleared when the sheet closes) ---------------------------
  String cardNumber = '';
  String expiry = '';
  String cvv = '';
  String holderName = '';
  bool saveCard = true;
  String phone = '';

  WalletProvider _wallet = WalletProvider.frimi;
  WalletProvider get wallet => _wallet;

  HostedChallenge? _challenge;
  HostedChallenge? get challenge => _challenge;

  bool _nativeReady = false;
  bool get nativeWalletAvailable => _nativeReady;
  bool _nativeBusy = false;
  bool get busy => _nativeBusy;

  String _processingWith = '';
  String get processingWith => _processingWith;

  /// True while the provider's hosted card page is being requested.
  bool _openingCardPage = false;

  /// How long the card page request may take before the sheet says it is slow.
  static const Duration slowRequestHint = Duration(seconds: 8);
  Timer? _slowTimer;
  bool _processingSlow = false;

  /// The request has taken longer than usual; the screen offers to cancel.
  bool get processingSlow => _processingSlow;

  /// Headline of the processing screen.
  String get processingTitle =>
      _openingCardPage
          ? 'Opening the secure card page'
          : 'Confirming with $_processingWith';

  /// Only the card page request can be abandoned; a charge in flight cannot.
  bool get canCancelProcessing =>
      _step == PaymentStep.processing && _openingCardPage;

  String _paidWith = '';
  PaymentReceipt? _receipt;
  PaymentReceipt? get receipt => _receipt;

  /// What the customer tried to pay with, e.g. "VISA ending 4242".
  String get paidWith => _paidWith;

  /// When the current failure happened.
  DateTime failedAt = DateTime.now();

  String failureTitle = '';
  String failureMessage = '';
  String? _failureCode;
  bool _recoverable = false;

  /// Which screen "Try again" should return to after a failure.
  PaymentStep _retryStep = PaymentStep.methods;
  PaymentStep get retryStep => _retryStep;

  int _countdown = 0;
  int get countdownSeconds => _countdown;

  Timer? _countdownTimer;
  Timer? _autoCloseTimer;

  // ---- Payment session ------------------------------------------------------
  /// [PaymentFailure.code] when the sheet closed because the payment session
  /// (the checkout's client secret) ran out.
  static const String sessionExpiredCode = 'session_expired';

  /// How long before the end the sheet warns that the session is ending.
  static const Duration sessionWarningLead = Duration(seconds: 60);

  /// The session is treated as over this much before the backend's expiry, so
  /// a payment started in its last seconds still reaches the backend in time.
  static const Duration sessionSafetyMargin = Duration(seconds: 15);

  DateTime? _sessionEndsAt;
  Timer? _sessionTimer;
  bool _sessionEnded = false;
  int _sessionSecondsLeft = 0;

  /// The session ends within [sessionWarningLead]; the sheet shows a warning.
  bool get sessionEndingSoon =>
      !_sessionEnded &&
      _sessionEndsAt != null &&
      _sessionSecondsLeft <= sessionWarningLead.inSeconds &&
      _step != PaymentStep.success &&
      _step != PaymentStep.failed;

  /// Whole seconds left in the session while [sessionEndingSoon].
  int get sessionSecondsLeft => _sessionSecondsLeft;

  /// The session ran out while a payment was already on its way; the sheet
  /// closes once the customer could start another one.
  bool get sessionEnded => _sessionEnded;

  int _generation = 0;
  int _loadGeneration = 0;
  bool _disposed = false;

  // ---- Derived --------------------------------------------------------------
  CardBrand? get brand => CardBrand.detect(cardNumber);

  bool get cardComplete {
    final digits = digitsOnly(cardNumber);
    return digits.length >= 15 &&
        passesLuhn(cardNumber) &&
        isExpiryValid(expiry) &&
        digitsOnly(cvv).length >= (brand == CardBrand.amex ? 4 : 3) &&
        // The card service rejects a payment without a name on the card.
        holderName.trim().isNotEmpty;
  }

  bool get phoneComplete => _phoneNational.length == 9;

  String get cardLabel {
    final last4 = digitsOnly(cardNumber);
    final tail = last4.length >= 4 ? last4.substring(last4.length - 4) : '';
    final name = brand?.label ?? 'Card';
    return tail.isEmpty ? name : '$name ending $tail';
  }

  /// Whether a given step can be dismissed with the close button.
  bool get canClose =>
      _step == PaymentStep.methods ||
      _step == PaymentStep.success ||
      _step == PaymentStep.failed;

  bool get canGoBack =>
      _step == PaymentStep.card ||
      _step == PaymentStep.discounts ||
      (_step == PaymentStep.wallet && !_walletSending);

  // ---- Lifecycle ------------------------------------------------------------
  Future<void> init() async {
    if (config.googlePay && !OnepayFeatures.googlePay && config.debugLogs) {
      debugPrint(
        '[OnepayIpg] Google Pay is not available in this version yet; '
        'OnepayConfig.googlePay is ignored.',
      );
    }
    await _loadCheckout();
  }

  /// How long the methods wait for the Google Pay device check.
  static const Duration nativeWalletCheckTimeout = Duration(seconds: 2);

  /// Asks the device whether it can pay with Google Pay, in the environment
  /// the backend chose for this checkout.
  Future<void> _checkNativeWallet() async {
    final native = config.nativeWallet;
    final setup = _googlePay;
    if (native == null || setup == null || !_methods.googlePay) return;
    final ready = await native.isReady(setup);
    if (_disposed || !identical(setup, _googlePay)) return;
    _nativeReady = ready;
    notifyListeners();
  }

  /// Starts the session's transaction, then asks the gateway for its options.
  Future<void> _loadCheckout() async {
    final gen = ++_loadGeneration;
    _loadError = null;
    _setLoadState(LoadState.loading);
    try {
      final client = config.client;
      final created = await client.startTransaction(request: request);
      if (_disposed || gen != _loadGeneration) return;
      final options = await client.fetchPaymentOptions(transaction: created);
      if (_disposed || gen != _loadGeneration) return;
      _transaction = created;
      _startSessionClock(created.sessionLifetime);
      _options = options;
      _googlePay = _withMerchantId(options.googlePay);
      _methods = PaymentMethods.resolve(
        options.providerKeys,
        supportedWallets: config.wallets,
      );
      // Before the methods show, so the Google Pay button doesn't pop in
      // later; a slow device check doesn't hold them up.
      _nativeReady = false;
      await _checkNativeWallet().timeout(
        nativeWalletCheckTimeout,
        onTimeout: () {},
      );
      if (_disposed || gen != _loadGeneration) return;
      _setLoadState(LoadState.ready);
      // In the background, so the list is usually there when it is opened.
      if (_eligibleForDiscount) unawaited(_loadDiscounts());
    } on Object catch (e) {
      if (_disposed || gen != _loadGeneration) return;
      _loadError =
          e is OnepayApiException
              ? e
              : const OnepayApiException(
                OnepayApiErrorKind.invalid,
                'Unexpected error while loading the checkout.',
              );
      _setLoadState(LoadState.error);
    }
  }

  /// "Try again" on the loading error.
  Future<void> retryLoad() {
    if (_loadState != LoadState.error) return Future<void>.value();
    return _loadCheckout();
  }

  void _setLoadState(LoadState next) {
    _loadState = next;
    if (!_disposed) notifyListeners();
  }

  void _go(PaymentStep next) {
    if (_sessionEnded && _startsAPayment(next)) {
      // Nothing more can be paid in this session.
      _endSession();
      return;
    }
    _cancelTimers();
    _processingSlow = false;
    if (next != PaymentStep.processing) _openingCardPage = false;
    _step = next;
    notifyListeners();
  }

  void _cancelTimers() {
    _watchTimer?.cancel();
    _watchTimer = null;
    _slowTimer?.cancel();
    _slowTimer = null;
    _countdownTimer?.cancel();
    _countdownTimer = null;
    _autoCloseTimer?.cancel();
    _autoCloseTimer = null;
  }

  // ---- Payment session ------------------------------------------------------
  void _startSessionClock(Duration? lifetime) {
    _sessionTimer?.cancel();
    _sessionTimer = null;
    _sessionEnded = false;
    _sessionEndsAt = null;
    if (lifetime == null) return;
    _sessionEndsAt = clock.now().add(lifetime - sessionSafetyMargin);
    _tickSession();
    if (_sessionEnded) return;
    _sessionTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      _tickSession();
    });
  }

  void _tickSession() {
    final endsAt = _sessionEndsAt;
    if (endsAt == null || _sessionEnded || _result.isCompleted) return;
    final left = endsAt.difference(clock.now());
    if (left <= Duration.zero) {
      _sessionTimer?.cancel();
      _sessionTimer = null;
      _sessionEnded = true;
      _sessionSecondsLeft = 0;
      if (_paymentInFlight) {
        // The payment finishes on its own; the sheet closes after it.
        notifyListeners();
      } else {
        _endSession();
      }
      return;
    }
    final seconds = (left.inMilliseconds / 1000).ceil();
    final warn = seconds <= sessionWarningLead.inSeconds;
    final changed = seconds != _sessionSecondsLeft;
    _sessionSecondsLeft = seconds;
    if (warn && changed && !_disposed) notifyListeners();
  }

  /// A charge, a bank page or a wallet approval is under way, or its result
  /// is on screen. Closing now would hide how the payment ended.
  bool get _paymentInFlight => switch (_step) {
    PaymentStep.processing => !_openingCardPage,
    PaymentStep.hosted ||
    PaymentStep.walletWait ||
    PaymentStep.success ||
    PaymentStep.failed => true,
    PaymentStep.wallet => _walletSending,
    _ => _nativeBusy,
  };

  static bool _startsAPayment(PaymentStep step) => switch (step) {
    PaymentStep.methods ||
    PaymentStep.discounts ||
    PaymentStep.card ||
    PaymentStep.wallet => true,
    _ => false,
  };

  /// Closes the sheet with [sessionExpiredCode].
  void _endSession() {
    if (_result.isCompleted) return;
    failedAt = DateTime.now();
    failureTitle = 'Payment session ended';
    failureMessage =
        'Your payment session has ended. Please start the payment again.';
    _failureCode = sessionExpiredCode;
    _step = PaymentStep.failed;
    close();
  }

  // ---- Form edits -----------------------------------------------------------
  void setCardNumber(String v) {
    cardNumber = v;
    notifyListeners();
  }

  void setExpiry(String v) {
    expiry = v;
    notifyListeners();
  }

  void setCvv(String v) {
    cvv = v;
    notifyListeners();
  }

  void setHolderName(String v) {
    holderName = v;
    notifyListeners();
  }

  void setPhone(String v) {
    phone = v;
    _walletProblem = null;
    notifyListeners();
  }

  void toggleSaveCard() {
    saveCard = !saveCard;
    notifyListeners();
  }

  // ---- Navigation -----------------------------------------------------------
  void goToCard() {
    if (_methods.cardFlow != CardFlow.own) return;
    _go(PaymentStep.card);
  }

  /// The "Debit or credit card" row: the sheet's own form, or the provider's
  /// hosted page, depending on what the backend enabled.
  Future<void> openCard() async {
    switch (_methods.cardFlow) {
      case CardFlow.own:
        goToCard();
      case CardFlow.hosted:
        await _startHostedCard();
      case null:
        break;
    }
  }

  /// The "Visa or Mastercard" row, shown next to the Amex one (see
  /// [PaymentMethods.splitCard]).
  Future<void> openHostedCard() async {
    if (!_methods.splitCard) return;
    await _startHostedCard();
  }

  /// Back to the payment options. A discount belongs to the card path, so it is
  /// removed first: wallets and Google Pay always charge the full amount.
  Future<void> goToMethods() => _withoutDiscount(() {
    _generation++;
    _go(PaymentStep.methods);
  });

  Future<void> back() async {
    if (discountBusy || _walletSending) return;
    if (_step == PaymentStep.card && _serverDiscount != _ServerDiscount.none) {
      _go(PaymentStep.discounts);
      return;
    }
    await goToMethods();
  }

  // ---- Card discounts -------------------------------------------------------
  DiscountsState _discountsState = DiscountsState.idle;
  DiscountsState get discountsState => _discountsState;

  List<CardDiscount> _discounts = const [];
  List<CardDiscount> get discounts => _discounts;

  CardDiscount? _offer;
  AppliedDiscount? _applied;

  /// The offer the customer chose; set while its discount is applied.
  CardDiscount? get offer => _offer;
  bool get hasDiscount => _applied != null;

  /// Whether [discount] is the one the backend holds right now.
  bool isApplied(CardDiscount discount) =>
      hasDiscount &&
      _serverDiscount == _ServerDiscount.applied &&
      _offer?.discountId == discount.discountId;

  _ServerDiscount _serverDiscount = _ServerDiscount.none;
  int? _resetTotalMinor;

  /// The offer whose apply call is running.
  String? _applyingId;
  String? get applyingDiscountId => _applyingId;

  bool _resetting = false;
  bool get resettingDiscount => _resetting;
  bool get discountBusy => _applyingId != null || _resetting;

  DiscountProblem? _discountProblem;
  DiscountProblem? get discountProblem => _discountProblem;

  /// The price without a discount.
  int get fullAmountMinor => _resetTotalMinor ?? request.amountMinor;

  /// What the customer pays now. Always the backend's total, never worked out
  /// here.
  int get payableMinor => _applied?.totalPayableMinor ?? fullAmountMinor;

  int get savedMinor => _applied?.discountMinor ?? 0;

  /// The percentage of the applied discount, e.g. "15".
  String get discountPercentLabel =>
      formatPercent(_applied?.percentage ?? _offer?.percentage ?? 0);

  /// PAYCORP checkouts are never eligible: the card is typed on the provider's
  /// page, where it cannot be matched to the offer. That includes merchants
  /// with two card rows.
  bool get _eligibleForDiscount =>
      (_options?.eligibleForDiscount ?? false) &&
      _methods.cardFlow == CardFlow.own &&
      !_methods.splitCard;

  /// Whether to show the way to the discounts; not once the list came back
  /// empty.
  bool get discountsOffered =>
      _eligibleForDiscount &&
      !(_discountsState == DiscountsState.ready && _discounts.isEmpty);

  /// The largest percentage on offer, once the list is loaded.
  String? get topDiscountPercent =>
      _discounts.isEmpty
          ? null
          : formatPercent(
            _discounts.map((d) => d.percentage).reduce((a, b) => a > b ? a : b),
          );

  /// Whether the typed card may pay at the lower price.
  DiscountCardMatch get cardMatch {
    final applied = _applied;
    if (applied == null) return DiscountCardMatch.unchecked;
    return matchDiscountCard(
      cardNumber,
      applied.bins.isNotEmpty ? applied.bins : _offer?.bins ?? const [],
    );
  }

  /// Whether the Pay button is enabled: the form is complete, the card fits the
  /// discount and the total is certain.
  bool get canPayCard =>
      cardComplete &&
      cardMatch != DiscountCardMatch.mismatch &&
      !discountBusy &&
      _serverDiscount != _ServerDiscount.unknown;

  Future<void> _loadDiscounts() async {
    final tx = _transaction;
    if (tx == null || _discountsState == DiscountsState.loading) return;
    final gen = _loadGeneration;
    _discountsState = DiscountsState.loading;
    notifyListeners();
    try {
      final list = await config.client.fetchDiscounts(
        request: request,
        transaction: tx,
      );
      if (_disposed || gen != _loadGeneration) return;
      _discounts = list;
      _discountsState = DiscountsState.ready;
    } on Object {
      if (_disposed || gen != _loadGeneration) return;
      _discountsState = DiscountsState.error;
    }
    notifyListeners();
  }

  /// "Try again" on the discounts that did not load.
  Future<void> retryDiscounts() => _loadDiscounts();

  /// "Card discounts available", on the payment options or the card form.
  void openDiscounts() {
    if (!discountsOffered || discountBusy) return;
    _discountProblem = null;
    _go(PaymentStep.discounts);
    if (_discountsState == DiscountsState.error) unawaited(_loadDiscounts());
  }

  /// Applies [discount] and opens the card form with the new total. A
  /// transaction holds one discount, so the current one is reset first.
  Future<void> chooseDiscount(CardDiscount discount) async {
    final tx = _transaction;
    if (tx == null || discountBusy || _step != PaymentStep.discounts) return;
    if (isApplied(discount)) {
      _discountProblem = null;
      _go(PaymentStep.card);
      return;
    }
    _applyingId = discount.discountId;
    _discountProblem = null;
    notifyListeners();
    if (!await _reset()) {
      _applyingId = null;
      if (!_disposed) notifyListeners();
      return;
    }
    try {
      final applied = await config.client.applyDiscount(
        request: request,
        transaction: tx,
        discount: discount,
      );
      if (_disposed) return;
      _applied = applied;
      _offer = discount;
      _serverDiscount = _ServerDiscount.applied;
      _applyingId = null;
      _go(PaymentStep.card);
    } on Object catch (e) {
      if (_disposed) return;
      if (!_rejected(e)) {
        // No clear answer: it may have been applied. Make sure it is not.
        _serverDiscount = _ServerDiscount.unknown;
        await _reset();
        if (_disposed) return;
      }
      _applyingId = null;
      _discountProblem = DiscountProblem.notApplied;
      notifyListeners();
    }
  }

  /// "Remove" and "Remove discount and pay …" on the card form. Only the
  /// discount goes; the typed card stays, and nothing is charged.
  Future<void> removeDiscount() => _withoutDiscount(notifyListeners);

  /// "Pay without a discount" on the discounts step.
  Future<void> payWithoutDiscount() =>
      _withoutDiscount(() => _go(PaymentStep.card));

  /// Runs [next] once the backend holds no discount. When the reset fails the
  /// customer stays where the problem can be shown.
  Future<void> _withoutDiscount(VoidCallback next) async {
    if (discountBusy) return;
    _discountProblem = null;
    if (_serverDiscount != _ServerDiscount.none) {
      final gen = _generation;
      final from = _step;
      final ok = await _reset();
      if (_disposed || gen != _generation || from != _step) return;
      if (!ok) {
        if (_step != PaymentStep.card && _step != PaymentStep.discounts) {
          _go(PaymentStep.discounts);
        }
        return;
      }
    }
    next();
  }

  /// Makes sure the backend holds no discount. Returns false, with
  /// [discountProblem] set, when that could not be confirmed.
  Future<bool> _reset() async {
    final tx = _transaction;
    if (_serverDiscount == _ServerDiscount.none || tx == null) return true;
    _resetting = true;
    notifyListeners();
    var cleared = false;
    try {
      _resetTotalMinor = await config.client.resetDiscount(
        request: request,
        transaction: tx,
      );
      cleared = true;
    } on Object catch (e) {
      // After an unclear call, a clear refusal means there was nothing to
      // remove. Any other unclear answer leaves the total unknown.
      if (_rejected(e)) {
        cleared = _serverDiscount == _ServerDiscount.unknown;
      } else {
        _serverDiscount = _ServerDiscount.unknown;
      }
    }
    _resetting = false;
    if (cleared) {
      _serverDiscount = _ServerDiscount.none;
      _applied = null;
      _offer = null;
    } else {
      _discountProblem = DiscountProblem.notRemoved;
    }
    if (!_disposed) notifyListeners();
    return cleared && !_disposed;
  }

  /// Whether the backend answered clearly that it did not do what was asked,
  /// as opposed to a lost, failed or unreadable answer.
  static bool _rejected(Object e) {
    if (e is! OnepayApiException) return false;
    final status = e.httpStatus;
    return status != null &&
        status < 500 &&
        (e.kind == OnepayApiErrorKind.configuration ||
            e.kind == OnepayApiErrorKind.server);
  }

  void pickWallet(WalletProvider w) {
    if (!_methods.wallets.contains(w)) return;
    _wallet = w;
    _walletProblem = null;
    _go(PaymentStep.wallet);
  }

  // ---- Google Pay / Apple Pay ----------------------------------------------
  Future<void> payWithNativeWallet() async {
    final native = config.nativeWallet;
    final setup = _googlePay;
    final tx = _transaction;
    if (native == null ||
        setup == null ||
        tx == null ||
        _nativeBusy ||
        !nativeWalletShown) {
      return;
    }
    _nativeBusy = true;
    notifyListeners();
    final outcome = await native.request(
      setup,
      amountMinor: payableMinor,
      currency: request.currency,
    );
    _nativeBusy = false;
    if (_disposed) return;
    switch (outcome) {
      case NativeWalletCancelled():
        notifyListeners();
      case NativeWalletFailed(:final message):
        _retryStep = PaymentStep.methods;
        _fail(
          title: "Couldn't use ${native.label}",
          message: '$message Try another way to pay.',
          code: 'native_wallet_error',
        );
      case NativeWalletToken(:final paymentDataJson):
        _processingWith = native.label;
        _paidWith = native.label;
        _hostedBack = PaymentStep.methods;
        final gen = ++_generation;
        _go(PaymentStep.processing);
        _startSlowTimer(gen);
        try {
          final result = await config.client.chargeGooglePay(
            request: request,
            transaction: tx,
            setup: setup,
            paymentDataJson: paymentDataJson,
            paidWith: native.label,
          );
          if (_disposed || gen != _generation) return;
          await _continueCharge(gen, tx, result);
        } on Object catch (e) {
          if (_disposed || gen != _generation) return;
          _failApi(e);
        }
    }
  }

  /// Takes a card or Google Pay charge on from the service's answer: the bank's
  /// 3-D Secure page, the result poll, or the outcome. A failure leads back to
  /// [_hostedBack].
  Future<void> _continueCharge(
    int gen,
    CheckoutTransaction tx,
    CardChargeResult result,
  ) async {
    switch (result) {
      case ChallengeRequired(:final challenge):
        _challenge = challenge;
        _go(PaymentStep.hosted);
        _watchHosted(gen);
      case ChargePending():
        // Accepted; keep the processing screen up while the result is fetched.
        await _settle(
          gen,
          () => config.client.awaitPaymentResult(
            request: request,
            transaction: tx,
            paidWith: _paidWith,
          ),
          retry: _hostedBack,
        );
      case ChargeFinished(:final outcome):
        _apply(outcome, retry: _hostedBack);
    }
  }

  // ---- Card -----------------------------------------------------------------
  Future<void> submitCard() async {
    if (!canPayCard) return;
    final digits = digitsOnly(cardNumber);
    final exp = digitsOnly(expiry);
    final details = CardDetails(
      number: digits,
      expiryMonth: int.parse(exp.substring(0, 2)),
      expiryYear: 2000 + int.parse(exp.substring(2)),
      cvv: cvv,
      holderName: holderName.trim().isEmpty ? null : holderName.trim(),
    );
    final tx = _transaction;
    if (tx == null) return;
    final route = CardRoute.forNumber(digits);
    final providerId = _methods.providerIdFor(route.gatewayType);
    if (providerId == null && _methods.splitCard) {
      // A Visa or Mastercard on the Amex form; its own row takes it.
      _fail(
        title: 'Use the Visa or Mastercard option',
        message:
            'Visa and Mastercard are paid on a separate page. Choose "Visa or '
            'Mastercard" in the payment options. No money was taken.',
        code: 'card_not_accepted',
        recoverable: true,
      );
      return;
    }
    if (providerId == null) {
      // The merchant has no gateway for this card; say so before sending it.
      _fail(
        title: 'Card not accepted',
        message:
            route.gatewayType == 'MASTERCARD'
                ? 'This merchant does not accept Visa or Mastercard here. '
                    'Try another card or a wallet.'
                : 'This merchant accepts only Visa and Mastercard. '
                    'Try another card or a wallet.',
        code: 'card_not_accepted',
        retry: PaymentStep.card,
      );
      return;
    }
    _paidWith = cardLabel;
    _processingWith = 'your bank';
    _hostedBack = PaymentStep.card;
    final gen = ++_generation;
    _go(PaymentStep.processing);
    _startSlowTimer(gen);
    try {
      final result = await config.client.chargeCard(
        request: request,
        transaction: tx,
        providerId: providerId,
        card: details,
        saveCard: saveCard,
      );
      if (_disposed || gen != _generation) return;
      await _continueCharge(gen, tx, result);
    } on Object catch (e) {
      if (_disposed || gen != _generation) return;
      _failApi(e, retry: PaymentStep.card);
    }
  }

  /// Where a failure on or after the hosted page leads: the card form after
  /// the bank's 3-D Secure page for a typed card, the payment options after
  /// the provider's card page or Google Pay.
  PaymentStep _hostedBack = PaymentStep.card;

  Future<void> _startHostedCard() async {
    final tx = _transaction;
    if (tx == null) return;
    _paidWith = 'Card';
    _processingWith = 'your card provider';
    _hostedBack = PaymentStep.methods;
    final gen = ++_generation;
    _go(PaymentStep.processing);
    _openingCardPage = true;
    _startSlowTimer(gen);
    try {
      final page = await config.client.requestHostedCardPage(
        request: request,
        transaction: tx,
      );
      if (_disposed || gen != _generation) return;
      _challenge = page;
      _go(PaymentStep.hosted);
      _watchHosted(gen);
    } on Object catch (e) {
      if (_disposed || gen != _generation) return;
      _failApi(e);
    }
  }

  /// How often the result is checked while the provider's page is open.
  static const Duration hostedWatchInterval = Duration(seconds: 3);

  /// Failure code of a payment whose result could not be confirmed in time.
  static const String unconfirmedCode = 'unconfirmed';

  Timer? _watchTimer;

  /// Whether the failure was "the merchant has no card gateway". That
  /// failure keeps the sheet open and offers the other payment options.
  bool get merchantUnavailable =>
      _failureCode == Declined.merchantUnavailableCode;

  /// Whether the failure left the customer something to do on this sheet: the
  /// payment never reached the card service (no connection, timeout, a server
  /// or configuration error) or the merchant has no card gateway. The sheet
  /// then shows the short failure card with a button to carry on, instead of
  /// the final receipt-style failure.
  bool get recoverableFailure => _recoverable;

  /// The button under a recoverable failure. It goes where [retryStep] points:
  /// back to the card form, or to the payment options.
  String get retryLabel =>
      _retryStep == PaymentStep.methods
          ? 'Try another payment option'
          : 'Try again';

  /// A second button to pick another payment option, when the first one
  /// returns to the card form or the wallet instead.
  bool get offersOtherMethods =>
      _recoverable && _retryStep != PaymentStep.methods;

  /// Whether the failed screen may be left as a final result. After an
  /// unconfirmed payment it must not offer another attempt: the first one may
  /// still complete.
  bool get canRetry => _failureCode != unconfirmedCode;

  /// Whether the failed screen returns to the merchant by itself. Not when
  /// the customer still has other payment options to choose from.
  bool get failureAutoCloses =>
      config.failureAutoCloseDelay != null && canRetry && !_recoverable;

  /// While the provider's page is open, asks the backend for the result every
  /// few seconds. The page's return redirect is only a hint (it may never
  /// come, or may arrive before the backend knows); this is the source of
  /// truth. Stops when the step changes or [gen] is superseded.
  void _watchHosted(int gen) {
    final tx = _transaction;
    if (tx == null) return;
    _watchTimer = Timer(hostedWatchInterval, () async {
      if (_disposed || gen != _generation || _step != PaymentStep.hosted) {
        return;
      }
      try {
        final outcome = await config.client.checkPaymentResult(
          request: request,
          transaction: tx,
          paidWith: _paidWith,
        );
        if (_disposed || gen != _generation || _step != PaymentStep.hosted) {
          return;
        }
        if (outcome != null) {
          _generation++;
          _challenge = null;
          _apply(outcome, retry: _hostedBack);
          return;
        }
      } on Object {
        // A failed check is not a failed payment; ask again.
      }
      if (_disposed || gen != _generation || _step != PaymentStep.hosted) {
        return;
      }
      _watchHosted(gen);
    });
  }

  void _startSlowTimer(int gen) {
    _slowTimer = Timer(slowRequestHint, () {
      if (_disposed || gen != _generation) return;
      _processingSlow = true;
      notifyListeners();
    });
  }

  /// Ends the step with a failure card that fits what went wrong. Every
  /// message says no money was taken: these calls fail before any charge.
  void _failApi(Object e, {PaymentStep retry = PaymentStep.methods}) {
    final kind = e is OnepayApiException ? e.kind : null;
    switch (kind) {
      case OnepayApiErrorKind.timeout:
        _fail(
          title: 'Request timed out',
          message:
              'The payment service did not respond in time. No money was '
              'taken. Please try again.',
          code: 'timeout',
          retry: retry,
          recoverable: true,
        );
      case OnepayApiErrorKind.network:
        _fail(
          title: 'No connection',
          message:
              'Check your internet connection and try again. '
              'No money was taken.',
          code: 'network_error',
          retry: retry,
          recoverable: true,
        );
      case OnepayApiErrorKind.unauthorized || OnepayApiErrorKind.configuration:
        _fail(
          title: 'Card payments unavailable',
          message:
              'This payment cannot be started right now. Please contact '
              'the merchant. No money was taken.',
          code: 'configuration',
          // Another try cannot fix the merchant's setup.
          retry: PaymentStep.methods,
          recoverable: true,
        );
      case OnepayApiErrorKind.server || OnepayApiErrorKind.invalid || null:
        _fail(
          title: 'Something went wrong',
          message:
              'We could not start this payment. No money was taken. '
              'Please try again.',
          code: 'server_error',
          retry: retry,
          recoverable: true,
        );
    }
  }

  /// "Cancel" while the card page is still being requested.
  void cancelOpening() {
    if (!canCancelProcessing) return;
    _generation++;
    _go(PaymentStep.methods);
  }

  /// The hosted page could not be loaded in the web view.
  void hostedPageFailed() {
    if (_step != PaymentStep.hosted) return;
    _generation++;
    _challenge = null;
    _fail(
      title: 'Card page did not load',
      message: 'We could not load the page. No money was taken.',
      code: 'load_failed',
      retry: _hostedBack,
    );
  }

  /// Called by the hosted page when it reaches the return URL.
  Future<void> onHostedReturn(Uri returned) async {
    final current = _challenge;
    final tx = _transaction;
    if (current == null || tx == null || _step != PaymentStep.hosted) return;
    _processingWith = 'your bank';
    final gen = ++_generation;
    _go(PaymentStep.processing);
    await _settle(
      gen,
      () => config.client.completeHostedChallenge(
        request: request,
        transaction: tx,
        challenge: current,
        returnedUri: returned,
        paidWith: _paidWith,
      ),
      retry: _hostedBack,
    );
  }

  void cancelHosted() {
    _generation++;
    _challenge = null;
    _go(_hostedBack);
  }

  // ---- Wallet (FriMi, Qplus, HelaPay) ----------------------------------------
  /// How long past the approval time the result may still take to arrive
  /// before the sheet stops waiting for it.
  static const Duration walletResultGrace = Duration(seconds: 30);

  bool _walletSending = false;

  /// True while the approval request is being sent.
  bool get walletSending => _walletSending;

  WalletRequestRejected? _walletProblem;

  /// Why the last approval request was not sent; shown on the phone screen.
  WalletRequestRejected? get walletProblem => _walletProblem;

  /// The number without `+94` or a leading zero, e.g. `771234567`.
  String get _phoneNational => digitsOnly(formatPhone(phone));

  Future<void> sendWalletRequest() async {
    final tx = _transaction;
    if (!phoneComplete || _walletSending || tx == null) return;
    if (_step != PaymentStep.wallet) return;
    final gen = ++_generation;
    final wallet = _wallet;
    _paidWith = '${wallet.name} wallet';
    _processingWith = wallet.name;
    _walletSending = true;
    _walletProblem = null;
    notifyListeners();
    WalletRequestResult sent;
    try {
      sent = await config.client.requestWalletPayment(
        request: request,
        transaction: tx,
        wallet: wallet,
        phoneNational: _phoneNational,
      );
    } on Object catch (e) {
      sent = WalletMessages.forError(e, wallet);
    }
    if (_disposed || gen != _generation) return;
    _walletSending = false;
    if (sent is WalletRequestRejected) {
      _walletProblem = sent;
      notifyListeners();
      return;
    }
    _go(PaymentStep.walletWait);
    _startCountdown(gen);
    PaymentOutcome outcome;
    try {
      outcome = await config.client.awaitWalletApproval(
        request: request,
        transaction: tx,
        wallet: wallet,
        paidWith: _paidWith,
        timeout: config.walletApprovalTimeout,
      );
    } on Object {
      // The request is in the wallet app, so a lost answer is not a failure.
      outcome = const Unconfirmed();
    }
    if (_disposed || gen != _generation) return;
    _finishWallet(outcome);
  }

  /// Counts down by the clock, not by ticks: the customer approves in another
  /// app, where this one may be suspended.
  void _startCountdown(int gen) {
    final deadline = clock.now().add(config.walletApprovalTimeout);
    _countdown = config.walletApprovalTimeout.inSeconds;
    notifyListeners();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      final left = deadline.difference(clock.now());
      _countdown = left.isNegative ? 0 : (left.inMilliseconds / 1000).ceil();
      notifyListeners();
      if (_countdown > 0) return;
      // The client makes its last check now. Do not wait for it forever.
      timer.cancel();
      _countdownTimer = Timer(walletResultGrace, () {
        if (_disposed || gen != _generation) return;
        _generation++;
        _finishWallet(const Unconfirmed());
      });
    });
  }

  void _finishWallet(PaymentOutcome outcome) {
    if (outcome is! Unconfirmed) {
      _apply(outcome, retry: PaymentStep.wallet);
      return;
    }
    _fail(
      title: WalletMessages.unconfirmedTitle(_wallet),
      message: WalletMessages.unconfirmedMessage(_wallet),
      code: unconfirmedCode,
      retry: PaymentStep.wallet,
    );
  }

  /// "Open {wallet}" was tapped; the host launches the app link.
  Uri? get walletAppLink => _wallet.appLink;

  // ---- Outcomes ---------------------------------------------------------------
  Future<void> _settle(
    int gen,
    Future<PaymentOutcome> Function() run, {
    required PaymentStep retry,
  }) async {
    try {
      final outcome = await run();
      if (_disposed || gen != _generation) return;
      _apply(outcome, retry: retry);
    } on Object {
      if (_disposed || gen != _generation) return;
      _fail(
        title: 'Something went wrong',
        message:
            'We could not confirm this payment. If money left your '
            'account it will be returned automatically.',
        code: 'network_error',
        retry: retry,
      );
    }
  }

  void _apply(PaymentOutcome outcome, {required PaymentStep retry}) {
    switch (outcome) {
      case Paid(:final receipt):
        _receipt = hasDiscount ? _discounted(receipt) : receipt;
        _go(PaymentStep.success);
        final delay = config.successAutoCloseDelay;
        if (delay != null) {
          _autoCloseTimer = Timer(delay, close);
        }
      case Declined(:final title, :final message, :final code):
        _fail(
          title: title,
          message: message,
          code: code,
          // Another card cannot help when the merchant has no card gateway.
          retry:
              code == Declined.merchantUnavailableCode
                  ? PaymentStep.methods
                  : retry,
          recoverable:
              code == Declined.merchantUnavailableCode ||
              code == Declined.gatewayErrorCode,
        );
      case Unconfirmed():
        _fail(
          title: 'We are still confirming your payment',
          message:
              'We have not heard back yet. Please do not pay again. If the '
              'payment went through, the merchant will be told; if not, any '
              'money taken is returned automatically.',
          code: unconfirmedCode,
          retry: retry,
        );
    }
  }

  /// The receipt with the total the backend confirmed when it applied the
  /// discount.
  PaymentReceipt _discounted(PaymentReceipt r) => PaymentReceipt(
    reference: r.reference,
    paidAt: r.paidAt,
    paidWith: r.paidWith,
    orderId: r.orderId,
    amountMinor: payableMinor,
    currency: r.currency,
    discountMinor: savedMinor,
  );

  void _fail({
    required String title,
    required String message,
    String? code,
    PaymentStep retry = PaymentStep.methods,
    bool recoverable = false,
  }) {
    _recoverable = recoverable;
    failedAt = DateTime.now();
    failureTitle = title;
    failureMessage = message;
    _failureCode = code;
    _retryStep = retry;
    _go(PaymentStep.failed);
    final delay = config.failureAutoCloseDelay;
    if (failureAutoCloses) {
      _autoCloseTimer = Timer(delay!, close);
    }
  }

  /// "Try another card" / "Try again": returns to where the failure came from.
  Future<void> retry() async {
    if (discountBusy) return;
    _clearSecrets();
    if (_retryStep == PaymentStep.methods) return goToMethods();
    _generation++;
    _go(_retryStep);
  }

  // ---- Closing ----------------------------------------------------------------
  /// Resolves [result] with the outcome that matches the current step.
  void close() {
    if (_result.isCompleted) return;
    _generation++;
    _loadGeneration++;
    _cancelTimers();
    _sessionTimer?.cancel();
    _sessionTimer = null;
    final PaymentResult value = switch (_step) {
      PaymentStep.success when _receipt != null => PaymentSuccess(_receipt!),
      PaymentStep.failed => PaymentFailure(
        title: failureTitle,
        message: failureMessage,
        code: _failureCode,
      ),
      _ => const PaymentCancelled(),
    };
    _clearSecrets();
    _result.complete(value);
  }

  void _clearSecrets() {
    cardNumber = '';
    expiry = '';
    cvv = '';
    holderName = '';
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelTimers();
    _sessionTimer?.cancel();
    _clearSecrets();
    if (!_result.isCompleted) _result.complete(const PaymentCancelled());
    super.dispose();
  }
}
