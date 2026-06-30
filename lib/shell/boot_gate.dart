import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/alert_relay.dart';
import '../core/flyer_bridge.dart';
import '../core/net_sensor.dart';
import '../core/vault_box.dart';
import '../core/verdict_gateway.dart';
import '../env/runtime_facade.dart';
import '../screens/main_menu.dart';
import '../state/launch_mode.dart';
import '../state/verdict.dart';
import 'alert_promo.dart';
import 'offline_view.dart';
import 'portal_stage.dart' deferred as portal;

/// Cold-start orchestrator + loading visuals.
///
/// Replaces the original `LoadingScreen`. Same look (vertical/horizontal
/// background image + horizontal progress bar + animated "Loading..."
/// text) but the progress bar is now tied to actual gray-flow milestones.
///
/// Routing rules (matches the TZ from /.cursor/rules/android_gray_guide.md):
///
///   LaunchMode.initial (first run ever):
///     • no internet              → OfflineView, retry brings us back here
///     • internet but no creds    → lock as native, go to game menu
///     • internet + creds         → init flyer → 30s attribution wait
///                                  → POST verdict → either PortalStage or
///                                    lock as native (LaunchMode.native).
///
///   LaunchMode.web (returning portal user):
///     • no internet              → OfflineView (do not show stale URL
///                                  because we can't load it anyway)
///     • pending push URL stashed → consume + open straight to PortalStage
///     • else                     → re-POST attribution (10s timeout)
///                                  → use the FRESH URL the verdict service
///                                    returns. If the call fails, fall back
///                                    to the cached URL. If neither exists
///                                    → OfflineView.
///
///   LaunchMode.native (returning game user):
///     • lock to portrait, go to the game menu. No network required.
class BootGate extends StatefulWidget {
  final VaultBox vault;
  final NetSensor netSensor;
  final FlyerBridge flyer;
  final VerdictGateway gateway;
  final AlertRelay alerts;

  const BootGate({
    super.key,
    required this.vault,
    required this.netSensor,
    required this.flyer,
    required this.gateway,
    required this.alerts,
  });

  @override
  State<BootGate> createState() => _BootGateState();
}

class _BootGateState extends State<BootGate>
    with TickerProviderStateMixin {
  late final AnimationController _track;
  late final AnimationController _dots;
  bool _moved = false;

  /// Completes once the gray-flow decision is known.
  final Completer<void> _decisionReady = Completer<void>();

  @override
  void initState() {
    super.initState();
    _track = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 4200),
    );
    _dots = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat();

    // The bar is no longer on a fixed-duration soft animation. Instead
    // each real boot milestone advances it via `_mark()`. That keeps the
    // bar's perceived velocity tied to actual progress: a fast verdict
    // returns a fast fill; a slow attribution makes the bar genuinely
    // crawl forward — but it always reaches 100% precisely at the
    // moment we navigate away from this screen.
    _track.value = 0;
    _route();
  }

  /// Advance the progress bar to [target] with a short easeOut hop.
  ///
  /// Calls earlier than the current value are ignored (the bar never
  /// goes backwards). The returned future awaits the animation so
  /// callers can sequence "do work → mark → do work → mark".
  Future<void> _mark(double target, {int duration = 320}) async {
    if (!mounted) return;
    if (target <= _track.value) return;
    await _track.animateTo(
      target,
      duration: Duration(milliseconds: duration),
      curve: Curves.easeOut,
    );
  }

  Future<void> _route() async {
    widget.alerts.onTokenRotation = _onTokenRotated;

    // Visible "we started" hop so the bar doesn't look frozen at 0
    // while Firebase is still booting on first launch.
    unawaited(_mark(0.08, duration: 250));

    // CRITICAL: AWAIT alerts.awaken() before any routing decision.
    // Inside awaken() we call Firebase.getInitialMessage(), which is
    // how a cold-start push tap delivers its URL. If we let routing
    // race that call, a user who taps a notification from a fully
    // killed app would never see the embedded URL — the gateway flow
    // would finish first and open whatever the verdict service returned.
    //
    // We intentionally wrap this in catchError instead of try/catch so
    // a broken Firebase config (no google-services.json yet) still lets
    // the rest of the boot continue.
    await widget.alerts.awaken().catchError((_) {});
    await _mark(0.20);

    // Cold-start push tap wins over EVERY other source — including
    // the LaunchMode persisted from a previous run. If the user got
    // here by tapping a notification, that URL is what they expect to
    // see, regardless of whether they were last on the portal or the
    // game.
    final String? coldStart = widget.alerts.takeColdStartUrl();
    if (coldStart != null && coldStart.isNotEmpty) {
      await widget.vault.writeLaunchMode(LaunchMode.web);
      await _mark(0.92);
      await _finishProgress();
      if (!mounted) return;
      _toPortal(coldStart);
      return;
    }

    final LaunchMode mode = widget.vault.readLaunchMode();
    await _mark(0.28);

    try {
      switch (mode) {
        case LaunchMode.initial:
          await _firstLaunch();
          break;
        case LaunchMode.web:
          await _returningWeb();
          break;
        case LaunchMode.native:
          await _returningNative();
          break;
      }
    } catch (e) {
      // Last-ditch fallback: if anything explodes during routing, lock
      // native mode so the user at least gets a working game.
      await widget.vault.writeLaunchMode(LaunchMode.native);
      _toGame();
    }
  }

  // ─── flows ────────────────────────────────────────────────────────

  Future<void> _firstLaunch() async {
    final bool live = await widget.netSensor.hasLiveLink();
    await _mark(0.38);
    if (!live) {
      await _finishProgress();
      if (!mounted) return;
      _toOffline();
      return;
    }

    // No credentials yet? Don't pretend to do a verdict call.
    if (RuntimeFacade.verdictEndpoint.isEmpty ||
        RuntimeFacade.partnerKey.isEmpty) {
      await widget.vault.writeLaunchMode(LaunchMode.native);
      await _mark(0.70);
      await _finishProgress();
      _toGame();
      return;
    }

    await widget.flyer.awaken();
    await _mark(0.55);

    await Future.wait(<Future<dynamic>>[
      widget.flyer.awaitAttribution(),
      widget.flyer.awaitDeepLink(),
    ]);
    await _mark(0.78);

    final Verdict verdict = await _askGateway();
    await _mark(0.92);

    if (verdict.ok && verdict.hasUrl) {
      await widget.vault.writeLaunchMode(LaunchMode.web);
      await _finishProgress();
      if (!mounted) return;
      _toPortal(verdict.url!);
    } else {
      await widget.vault.writeLaunchMode(LaunchMode.native);
      await _finishProgress();
      if (!mounted) return;
      _toGame();
    }
  }

  Future<void> _returningWeb() async {
    final bool live = await widget.netSensor.hasLiveLink();
    await _mark(0.40);
    if (!live) {
      await _finishProgress();
      if (!mounted) return;
      _toOffline();
      return;
    }

    // Note: cold-start push URL is already handled inside `_route()`
    // before we ever reach this method, so we don't re-check it here.

    final String? cached = await widget.vault.readPortalUrl();
    await _mark(0.48);

    if (RuntimeFacade.verdictEndpoint.isEmpty ||
        RuntimeFacade.partnerKey.isEmpty) {
      // Service no longer configured — fall back to cached URL or offline.
      await _mark(0.78);
      await _finishProgress();
      if (!mounted) return;
      if (cached != null && cached.isNotEmpty) {
        _toPortal(cached);
      } else {
        _toOffline();
      }
      return;
    }

    await widget.flyer.awaken();
    await _mark(0.58);

    await Future.wait(<Future<dynamic>>[
      widget.flyer.awaitAttribution(
        customTimeout: RuntimeFacade.attributionTimeoutReturn,
      ),
      widget.flyer.awaitDeepLink(),
    ]);
    await _mark(0.80);

    final Verdict verdict = await _askGateway();
    await _mark(0.92);

    await _finishProgress();
    if (!mounted) return;

    if (verdict.ok && verdict.hasUrl) {
      _toPortal(verdict.url!);
      return;
    }
    if (cached != null && cached.isNotEmpty) {
      _toPortal(cached);
      return;
    }
    _toOffline();
  }

  Future<void> _returningNative() async {
    // Native mode is permanently sticky — once the backend said "no", we
    // keep the user in the game forever (and never need internet again).
    // Sweep the bar across the remaining range so the user sees motion
    // even though there's no real network work to wait on.
    await _mark(0.50, duration: 240);
    await Future<void>.delayed(const Duration(milliseconds: 120));
    await _mark(0.78, duration: 280);
    await Future<void>.delayed(const Duration(milliseconds: 120));
    await _mark(0.92, duration: 240);
    await _finishProgress();
    if (!mounted) return;
    _toGame();
  }

  // ─── helpers ──────────────────────────────────────────────────────

  Future<Verdict> _askGateway() async {
    final String locale = Platform.localeName.replaceAll('-', '_');
    final Map<String, dynamic> payload = await widget.flyer.composePayload(
      locale: locale,
      pushToken: widget.alerts.token,
    );
    return widget.gateway.obtain(payload);
  }

  void _onTokenRotated(String token) async {
    final String locale = Platform.localeName.replaceAll('-', '_');
    final Map<String, dynamic> payload = await widget.flyer.composePayload(
      locale: locale,
      pushToken: token,
    );
    unawaited(widget.gateway.obtain(payload));
  }

  Future<void> _finishProgress() async {
    if (!_decisionReady.isCompleted) _decisionReady.complete();
    if (!mounted) return;
    // Whatever the current position is, sprint the remaining gap to 1.0.
    // 380ms feels snappy without being abrupt; the 260ms hold afterwards
    // gives the user a glimpse of the fully-filled bar before the next
    // route pushes — without it the bar would jump to 100% and disappear
    // in the same frame.
    await _track.animateTo(
      1.0,
      duration: const Duration(milliseconds: 380),
      curve: Curves.easeOut,
    );
    await Future<void>.delayed(const Duration(milliseconds: 260));
  }

  // ─── navigation ───────────────────────────────────────────────────

  Future<void> _toPortal(String url) async {
    if (_moved) return;
    _moved = true;

    await portal.loadLibrary();
    await portal.primePortal();
    if (!mounted) return;

    if (widget.vault.shouldShowAlertPromo()) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => AlertPromo(
            portalUrl: url,
            vault: widget.vault,
            alerts: widget.alerts,
            netSensor: widget.netSensor,
          ),
        ),
      );
    } else {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => portal.PortalStage(
            url: url,
            vault: widget.vault,
            alerts: widget.alerts,
            netSensor: widget.netSensor,
          ),
        ),
      );
    }
  }

  Future<void> _toGame() async {
    if (_moved) return;
    _moved = true;
    // Lock the orientation now — the game is portrait-only.
    await SystemChrome.setPreferredOrientations(const <DeviceOrientation>[
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(builder: (_) => const MainMenu()),
    );
  }

  void _toOffline() {
    if (_moved) return;
    _moved = true;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => OfflineView(
          retryBuilder: (_) => BootGate(
            vault: widget.vault,
            netSensor: widget.netSensor,
            flyer: widget.flyer,
            gateway: widget.gateway,
            alerts: widget.alerts,
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    widget.alerts.onTokenRotation = null;
    _track.dispose();
    _dots.dispose();
    super.dispose();
  }

  // ─── visuals ──────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final Orientation orient = MediaQuery.of(context).orientation;
    final bool portrait = orient == Orientation.portrait;
    final String bg = portrait
        ? 'assets/loadvertical.webp'
        : 'assets/loadhorizontal.webp';
    return Scaffold(
      body: SizedBox.expand(
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            Image.asset(bg, fit: BoxFit.cover),
            Positioned(
              left: 0,
              right: 0,
              bottom: portrait ? 80 : 40,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  _DotsText(controller: _dots),
                  const SizedBox(height: 16),
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: portrait ? 48 : 120,
                    ),
                    child: _TrackBar(controller: _track),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DotsText extends StatelessWidget {
  const _DotsText({required this.controller});
  final AnimationController controller;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (BuildContext context, Widget? _) {
        final int dotCount = ((controller.value * 3).floor() % 3) + 1;
        return Text(
          'Loading${'.' * dotCount}',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 26,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.4,
            shadows: <Shadow>[
              Shadow(color: Colors.black54, blurRadius: 6, offset: Offset(0, 2)),
            ],
          ),
        );
      },
    );
  }
}

class _TrackBar extends StatelessWidget {
  const _TrackBar({required this.controller});
  final AnimationController controller;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: Container(
        height: 22,
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.35),
          border: Border.all(color: Colors.white, width: 2),
          borderRadius: BorderRadius.circular(20),
        ),
        child: AnimatedBuilder(
          animation: controller,
          builder: (BuildContext _, Widget? _) {
            return LayoutBuilder(
              builder: (BuildContext _, BoxConstraints box) {
                return Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    width: box.maxWidth * controller.value,
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        colors: <Color>[
                          Color(0xFFFFD24A),
                          Color(0xFFFF8A00),
                        ],
                      ),
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
