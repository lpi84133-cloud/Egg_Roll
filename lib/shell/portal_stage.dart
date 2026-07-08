import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../core/agent_client.dart';
import '../core/alert_relay.dart';
import '../core/net_sensor.dart';
import '../core/vault_box.dart';
import '../env/runtime_facade.dart';
import 'offline_view.dart';

/// Optional pre-warmer hook — kept symmetric with `deferred` callers.
Future<void> primePortal() async {}

/// Full-screen WebView stage for the gray flow.
///
/// Responsibilities:
///   • Render the partner URL with a real-device User-Agent.
///   • Stay full-screen + immersive in any orientation.
///   • Apply the camera-notch insets in landscape so content never goes
///     under the cutout.
///   • Inject CSS to neutralise sites that respect `safe-area-inset-*`
///     vars (otherwise we get coloured stripes top/bottom on notched OEMs).
///   • Inject a keyboard scroll fix so inputs don't hide behind the IME.
///   • Watch connectivity & debounce drops by 700ms.
///   • Survive too-many-redirect loops (retry up to 3 times).
///   • Capture push URLs that arrive while the stage is alive.
class PortalStage extends StatefulWidget {
  final String url;
  final VaultBox vault;
  final AlertRelay alerts;
  final NetSensor netSensor;

  const PortalStage({
    super.key,
    required this.url,
    required this.vault,
    required this.alerts,
    required this.netSensor,
  });

  @override
  State<PortalStage> createState() => _PortalStageState();
}

class _PortalStageState extends State<PortalStage>
    with WidgetsBindingObserver {
  late final WebViewController _web;
  bool _spinning = true;
  bool _routedOffline = false;
  StreamSubscription<List<ConnectivityResult>>? _connSub;
  Timer? _offlineDebounce;

  String? _lastMainFrame;
  int _redirectRetries = 0;

  void _applyImmersive() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _applyImmersive();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    // PortalStage allows both orientations.
    SystemChrome.setPreferredOrientations(const <DeviceOrientation>[
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    _applyImmersive();

    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent(roamAgent.agentLine)
      ..setBackgroundColor(const Color(0xFF000000))
      ..enableZoom(false)
      ..setNavigationDelegate(NavigationDelegate(
        onPageStarted: (String _) {
          if (mounted) setState(() => _spinning = true);
        },
        onPageFinished: (String _) {
          if (mounted) setState(() => _spinning = false);
          _redirectRetries = 0;
          _stripSafeArea();
          _attachKeyboardFix();
        },
        onWebResourceError: (WebResourceError err) {
          if (err.isForMainFrame != true) return;
          final String blurb = err.description.toLowerCase();

          final bool tooManyRedirects = blurb.contains('too_many_redirects') ||
              blurb.contains('too many redirects') ||
              err.errorCode == -1007 ||
              err.errorCode == -9;
          if (tooManyRedirects &&
              _lastMainFrame != null &&
              _redirectRetries < 3) {
            _redirectRetries++;
            _web.loadRequest(Uri.parse(_lastMainFrame!));
            return;
          }

          // Cover the native Chrome error page immediately. Without this,
          // the user briefly sees the Android-robot icon while we DNS-probe.
          if (mounted) setState(() => _spinning = true);

          final bool dnsOrDisconnect =
              blurb.contains('name_not_resolved') ||
                  blurb.contains('err_name_not_resolved') ||
                  blurb.contains('internet_disconnected') ||
                  blurb.contains('network_changed') ||
                  err.errorCode == -105 ||
                  err.errorCode == -106 ||
                  err.errorCode == -21;
          if (dnsOrDisconnect) {
            _routeOffline();
          } else {
            _probeAndMaybeOffline();
          }
        },
        onNavigationRequest: (NavigationRequest req) {
          final Uri? uri = Uri.tryParse(req.url);
          if (uri == null) return NavigationDecision.prevent;
          final String scheme = uri.scheme;
          if (scheme == 'http' ||
              scheme == 'https' ||
              scheme == 'about' ||
              scheme == 'data' ||
              scheme == 'blob') {
            if (req.isMainFrame) _lastMainFrame = req.url;
            return NavigationDecision.navigate;
          }
          unawaited(_launchExternal(uri));
          return NavigationDecision.prevent;
        },
      ));

    _configurePlatform();
    _web.loadRequest(Uri.parse(widget.url));

    widget.alerts.onAlertUrl = (String url) {
      if (mounted) _web.loadRequest(Uri.parse(url));
    };

    _connSub = widget.netSensor.changes.listen((List<ConnectivityResult> all) {
      final bool allNone =
          all.every((ConnectivityResult r) => r == ConnectivityResult.none);
      if (!allNone) {
        _offlineDebounce?.cancel();
        return;
      }
      _offlineDebounce?.cancel();
      _offlineDebounce = Timer(RuntimeFacade.offlineDebounce, _routeOffline);
    });
  }

  void _configurePlatform() {
    if (!Platform.isAndroid) return;
    if (_web.platform is! AndroidWebViewController) return;
    final AndroidWebViewController ctrl =
        _web.platform as AndroidWebViewController;
    ctrl.setMediaPlaybackRequiresUserGesture(false);
    ctrl.setOnShowFileSelector(_onFilePick);

    final AndroidWebViewCookieManager cookies = AndroidWebViewCookieManager(
      AndroidWebViewCookieManagerCreationParams
          .fromPlatformWebViewCookieManagerCreationParams(
        const PlatformWebViewCookieManagerCreationParams(),
      ),
    );
    cookies.setAcceptThirdPartyCookies(ctrl, true);
  }

  Future<List<String>> _onFilePick(FileSelectorParams params) async {
    try {
      final FilePickerResult? picked = await FilePicker.platform.pickFiles(
        allowMultiple: params.mode == FileSelectorMode.openMultiple,
        type: FileType.any,
      );
      if (picked == null) return <String>[];
      return picked.files
          .where((PlatformFile f) => f.path != null)
          .map((PlatformFile f) => Uri.file(f.path!).toString())
          .toList();
    } catch (_) {
      return <String>[];
    }
  }

  Future<void> _probeAndMaybeOffline() async {
    final bool live = await widget.netSensor.hasLiveLink();
    if (live || !mounted) return;
    _routeOffline();
  }

  void _routeOffline() {
    if (_routedOffline || !mounted) return;
    _routedOffline = true;
    // Capture the last page the user was on so that RETRY returns them to
    // that exact URL rather than restarting from the initial entry point.
    final String resumeUrl = _lastMainFrame ?? widget.url;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => OfflineView(
          retryBuilder: (_) => PortalStage(
            url: resumeUrl,
            vault: widget.vault,
            alerts: widget.alerts,
            netSensor: widget.netSensor,
          ),
        ),
      ),
    );
  }

  Future<void> _launchExternal(Uri uri) async {
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  /// Neutralises notch-induced safe-area gaps without breaking the site's
  /// own padding/margin layout.
  ///
  /// Strategy (three separate rules, strictly scoped):
  ///   1. `:root` CSS variables — zero out every env(safe-area-inset-*)
  ///      alias so sites that read those vars don't add empty strips.
  ///   2. `padding-top` / `margin-top` ONLY on known service wrappers
  ///      (.app-header, .gameview-mobile-header) — removes the top chrome
  ///      that would otherwise sit below the notch.
  ///   3. Never touch padding-left / padding-right / horizontal margins —
  ///      those belong to the site's layout and must stay intact.
  ///
  /// Re-applies on every SPA history mutation. Skips while the keyboard
  /// is open to avoid IME jitter.
  void _stripSafeArea() {
    _web.runJavaScript(r'''
(function(){
  if (window.__eggInsetKillRunning) return;
  window.__eggInsetKillRunning = true;
  var STYLE_ID = '__egg_inset_kill';
  // Rule 1: zero CSS-variable aliases for env(safe-area-inset-*).
  // Rule 2: remove top-only spacing on known service wrapper elements.
  // Rule 3: no horizontal padding/margin changes — site layout untouched.
  var CSS =
    ':root{' +
      '--safe-area-inset-top:0px!important;' +
      '--safe-area-inset-right:0px!important;' +
      '--safe-area-inset-bottom:0px!important;' +
      '--safe-area-inset-left:0px!important;' +
      '--sat:0px!important;--sar:0px!important;' +
      '--sab:0px!important;--sal:0px!important;' +
    '}' +
    '.app-header,.gameview-mobile-header{' +
      'padding-top:0!important;margin-top:0!important;' +
    '}';
  function kbOpen(){
    if (!window.visualViewport) return false;
    return window.visualViewport.height < window.innerHeight * 0.75;
  }
  function paint(){
    if (kbOpen()) return;
    var head = document.head || document.documentElement;
    if (!head) return;
    var meta = document.querySelector('meta[name="viewport"]');
    if (meta && !/viewport-fit\s*=\s*contain/i.test(meta.getAttribute('content')||'')) {
      var content = (meta.getAttribute('content')||'')
        .replace(/,?\s*viewport-fit\s*=\s*\w+/ig, '').trim();
      meta.setAttribute('content', content + (content ? ', ' : '') + 'viewport-fit=contain');
    }
    var style = document.getElementById(STYLE_ID);
    if (!style){
      style = document.createElement('style');
      style.id = STYLE_ID;
      head.appendChild(style);
    }
    if (style.textContent !== CSS) style.textContent = CSS;
  }
  paint();
  ['pushState','replaceState'].forEach(function(fn){
    var prev = history[fn];
    history[fn] = function(){
      var r = prev.apply(this, arguments);
      setTimeout(paint, 80);
      setTimeout(paint, 400);
      return r;
    };
  });
  window.addEventListener('popstate', function(){ setTimeout(paint, 80); });
  setInterval(paint, 2500);
})();
''');
  }

  /// IME scroll-fix. Constraints (mirrored from webview_keyboard.mdc):
  ///   • behavior: 'auto' (NOT smooth — smooth scroll vs keyboard animation
  ///     produce a visible jump on every keystroke).
  ///   • single setTimeout @ 350ms after focusin (IME finishes rendering).
  ///   • visualViewport.resize fallback @ 120ms for OEMs that swallow focusin.
  void _attachKeyboardFix() {
    _web.runJavaScript(r'''
(function(){
  if (window.__eggKbFixOn) return;
  window.__eggKbFixOn = true;
  function isField(el){
    if (!el) return false;
    var tag = el.tagName;
    return tag === 'INPUT' || tag === 'TEXTAREA' || el.isContentEditable === true;
  }
  function hoist(){
    var el = document.activeElement;
    if (!isField(el)) return;
    var vv = window.visualViewport;
    if (vv){
      var rect = el.getBoundingClientRect();
      var bottom = vv.offsetTop + vv.height;
      if (rect.bottom > bottom - 20 || rect.top < vv.offsetTop){
        el.scrollIntoView({behavior:'auto', block:'nearest'});
      }
    } else {
      el.scrollIntoView({behavior:'auto', block:'nearest'});
    }
  }
  document.addEventListener('focusin', function(ev){
    if (isField(ev.target)) setTimeout(hoist, 350);
  });
  if (window.visualViewport){
    var last = window.visualViewport.height;
    window.visualViewport.addEventListener('resize', function(){
      var h = window.visualViewport.height;
      if (h < last) setTimeout(hoist, 120);
      last = h;
    });
  }
})();
''');
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _offlineDebounce?.cancel();
    _connSub?.cancel();
    widget.alerts.onAlertUrl = null;
    SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.manual,
      overlays: SystemUiOverlay.values,
    );
    SystemChrome.setPreferredOrientations(const <DeviceOrientation>[
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    super.dispose();
  }

  Future<void> _handleBack() async {
    if (await _web.canGoBack()) await _web.goBack();
  }

  @override
  Widget build(BuildContext context) {
    final MediaQueryData media = MediaQuery.of(context);
    final bool landscape = media.orientation == Orientation.landscape;
    final EdgeInsets webPadding = landscape
        ? EdgeInsets.only(
            // Camera notch lives on the side in landscape. Both sides
            // padded so the content is always centered between cutouts.
            left: media.viewPadding.left,
            right: media.viewPadding.right,
          )
        : EdgeInsets.only(top: media.viewPadding.top);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? result) async {
        if (!didPop) await _handleBack();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        // CRITICAL: must be false. Manifest already does adjustResize,
        // letting Flutter resize as well causes double-relayout jitter.
        resizeToAvoidBottomInset: false,
        body: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            Padding(
              padding: webPadding,
              child: WebViewWidget(controller: _web),
            ),
            if (_spinning)
              Container(
                color: Colors.black.withValues(alpha: 0.55),
                child: const Center(
                  child: CircularProgressIndicator(
                    strokeWidth: 3,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      Color(0xFFFFB347),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
