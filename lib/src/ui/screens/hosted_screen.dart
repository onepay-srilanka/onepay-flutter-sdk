import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../api/onepay_client.dart';
import '../../controller/payment_controller.dart';
import '../../theme/onepay_tokens.dart';
import '../widgets/components.dart';
import '../widgets/motion_widgets.dart';
import '../widgets/onepay_icon.dart';
import 'screen_shell.dart';

/// Replaces the WebView in tests.
typedef HostedPageBuilder =
    Widget Function(
      BuildContext context,
      HostedChallenge challenge,
      ValueChanged<Uri> onReturn,
      VoidCallback onLoaded,
    );

/// The bank's hosted page (3-D Secure) inside the sheet. Onepay keeps only the
/// slim banner above and the cancel footer below; the provider's page owns the
/// middle, edge to edge, with no inner padding.
class HostedScreen extends StatefulWidget {
  const HostedScreen({required this.controller, super.key});

  final PaymentController controller;

  /// Test seam so widget tests do not need a platform WebView.
  @visibleForTesting
  static HostedPageBuilder? debugBuilder;

  @override
  State<HostedScreen> createState() => _HostedScreenState();
}

class _HostedScreenState extends State<HostedScreen> {
  bool _loaded = false;
  late String _host;

  HostedChallenge get challenge => widget.controller.challenge!;

  @override
  void initState() {
    super.initState();
    _host = challenge.displayHost ?? challenge.url?.host ?? '';
  }

  void _onLoaded() {
    if (!mounted) return;
    setState(() => _loaded = true);
  }

  void _onReturn(Uri uri) => widget.controller.onHostedReturn(uri);

  void _onError() => widget.controller.hostedPageFailed();

  @override
  Widget build(BuildContext context) {
    final t = OnepayTokens.of(context);
    final builder = HostedScreen.debugBuilder;
    final minHeight = MediaQuery.textScalerOf(context).scale(_roomForChrome);
    return ScreenIn(
      child: LayoutBuilder(
        builder:
            (context, box) =>
                _page(context, t, builder, box.maxHeight >= minHeight),
      ),
    );
  }

  /// Shortest step that still shows the banner and the footer around the page.
  static const double _roomForChrome = 220;

  /// [chrome] is false when the keyboard leaves too little room. The banner and
  /// footer then collapse in place, so the web view keeps its position in the
  /// column and does not reload.
  Widget _page(
    BuildContext context,
    OnepayTokens t,
    HostedPageBuilder? builder,
    bool chrome,
  ) {
    return Column(
      children: [
        Visibility(
          visible: chrome,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                OnepayIcon(OnepayGlyph.lock, color: t.green),
                const SizedBox(width: 8),
                // Stacked, so that neither a long bank host nor large text
                // cuts the other off.
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text("You're on a secure payment page", style: t.support),
                      if (_host.isNotEmpty) Text(_host, style: t.caption),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: Container(
            decoration: BoxDecoration(
              color: t.mist,
              border: Border.symmetric(horizontal: BorderSide(color: t.line)),
            ),
            child: Stack(
              children: [
                Positioned.fill(
                  child:
                      builder != null
                          ? builder(context, challenge, _onReturn, _onLoaded)
                          : _ProviderWebView(
                            challenge: challenge,
                            onReturn: _onReturn,
                            onLoaded: _onLoaded,
                            onError: _onError,
                            onHost: (h) {
                              if (mounted && h.isNotEmpty && h != _host) {
                                setState(() => _host = h);
                              }
                            },
                          ),
                ),
                if (!_loaded)
                  Positioned.fill(
                    child: ColoredBox(
                      color: t.mist,
                      child: const _HostedLoading(),
                    ),
                  ),
              ],
            ),
          ),
        ),
        Visibility(
          visible: chrome,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    "Don't close this sheet until you're back here.",
                    style: t.caption,
                  ),
                ),
                TextActionButton(
                  label: 'Cancel',
                  onPressed: widget.controller.cancelHosted,
                  size: 14,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _HostedLoading extends StatelessWidget {
  const _HostedLoading();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Loading the secure page',
      child: const Padding(
        padding: EdgeInsets.fromLTRB(24, 28, 24, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ShimmerBox(height: 26, widthFactor: 0.48),
            SizedBox(height: 14),
            ShimmerBox(height: 14, widthFactor: 0.86),
            SizedBox(height: 14),
            ShimmerBox(height: 14, widthFactor: 0.72),
            SizedBox(height: 24),
            ShimmerBox(height: 48, radius: 10),
            SizedBox(height: 14),
            ShimmerBox(height: 48, radius: 10),
          ],
        ),
      ),
    );
  }
}

class _ProviderWebView extends StatefulWidget {
  const _ProviderWebView({
    required this.challenge,
    required this.onReturn,
    required this.onLoaded,
    required this.onError,
    required this.onHost,
  });

  final HostedChallenge challenge;
  final ValueChanged<Uri> onReturn;
  final VoidCallback onLoaded;
  final VoidCallback onError;
  final ValueChanged<String> onHost;

  @override
  State<_ProviderWebView> createState() => _ProviderWebViewState();
}

class _ProviderWebViewState extends State<_ProviderWebView> {
  late final WebViewController _web;

  /// Schemes the provider page may navigate to. Everything else is blocked.
  static const _allowed = {'https', 'about', 'data'};

  @override
  void initState() {
    super.initState();
    final ch = widget.challenge;
    final returnPrefix = ch.returnUrl.toString();
    _web =
        WebViewController()
          ..setJavaScriptMode(JavaScriptMode.unrestricted)
          ..setBackgroundColor(Colors.transparent)
          ..setNavigationDelegate(
            NavigationDelegate(
              onNavigationRequest: (request) {
                if (request.url.startsWith(returnPrefix)) {
                  widget.onReturn(Uri.parse(request.url));
                  return NavigationDecision.prevent;
                }
                final scheme = Uri.tryParse(request.url)?.scheme ?? '';
                return _allowed.contains(scheme)
                    ? NavigationDecision.navigate
                    : NavigationDecision.prevent;
              },
              onPageFinished: (_) => widget.onLoaded(),
              onWebResourceError: (error) {
                if (error.isForMainFrame ?? false) widget.onError();
              },
              onUrlChange: (change) {
                final host = Uri.tryParse(change.url ?? '')?.host ?? '';
                widget.onHost(host);
              },
            ),
          );
    final url = ch.url;
    if (url != null) {
      _web.loadRequest(url);
    } else {
      _web.loadHtmlString(ch.html!);
    }
  }

  @override
  Widget build(BuildContext context) => WebViewWidget(controller: _web);
}
