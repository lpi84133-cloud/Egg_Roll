import 'package:flutter/material.dart';

import '../core/alert_relay.dart';
import '../core/net_sensor.dart';
import '../core/vault_box.dart';
import 'portal_stage.dart';

/// Push-notification opt-in promo shown once before the portal stage.
///
/// Layout:
///   • Orientation-aware full-screen background image.
///   • Two stacked buttons near the bottom — Accept (filled, animated)
///     and Skip (outlined). Design is deliberately different from the
///     template (different border, different colour ramp, different
///     hit area) so the binary's UI fingerprint is unique.
class AlertPromo extends StatefulWidget {
  final String portalUrl;
  final VaultBox vault;
  final AlertRelay alerts;
  final NetSensor netSensor;

  const AlertPromo({
    super.key,
    required this.portalUrl,
    required this.vault,
    required this.alerts,
    required this.netSensor,
  });

  @override
  State<AlertPromo> createState() => _AlertPromoState();
}

class _AlertPromoState extends State<AlertPromo>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  Future<void> _onAccept() async {
    final bool granted = await widget.alerts.requestUserOptIn();
    if (!granted) {
      await widget.vault.snoozeAlertPromo();
    }
    _goToPortal();
  }

  Future<void> _onSkip() async {
    await widget.vault.snoozeAlertPromo();
    _goToPortal();
  }

  void _goToPortal() {
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => PortalStage(
          url: widget.portalUrl,
          vault: widget.vault,
          alerts: widget.alerts,
          netSensor: widget.netSensor,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final Size size = MediaQuery.of(context).size;
    final bool landscape =
        MediaQuery.of(context).orientation == Orientation.landscape;
    final String bg = landscape
        ? 'assets/Horizontal_Notifications_Screen.webp'
        : 'assets/Vertical_Notifications_Screen.webp';

    // Landscape: keep buttons narrow/compact so they sit in the bottom band
    // without covering the bell illustration. Align.bottomCenter guarantees
    // the column stays perfectly centred regardless of camera-notch insets
    // that would shift a Positioned widget off-axis.
    final double pillWidth =
        landscape ? size.height * 0.56 : size.width * 0.82;
    final double pillBottom =
        landscape ? size.height * 0.05 : size.height * 0.06;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          Image.asset(
            bg,
            fit: BoxFit.cover,
            width: size.width,
            height: size.height,
          ),
          // Same trick as offline_view: Positioned without top/height so
          // the Column sizes to its children, not to the Stack bounds.
          // left:0 + right:0 lets Center pin the column to the true
          // horizontal midpoint regardless of notch-induced insets.
          Positioned(
            left: 0,
            right: 0,
            bottom: pillBottom,
            child: Center(
              child: SizedBox(
                width: pillWidth,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    _AcceptPill(
                      pulse: _pulse,
                      onTap: _onAccept,
                      compact: landscape,
                    ),
                    SizedBox(height: landscape ? 8 : 14),
                    _SkipPill(onTap: _onSkip, compact: landscape),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AcceptPill extends StatefulWidget {
  final AnimationController pulse;
  final VoidCallback onTap;
  final bool compact;
  const _AcceptPill({
    required this.pulse,
    required this.onTap,
    this.compact = false,
  });

  @override
  State<_AcceptPill> createState() => _AcceptPillState();
}

class _AcceptPillState extends State<_AcceptPill> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _down = true),
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) {
        setState(() => _down = false);
        widget.onTap();
      },
      child: AnimatedBuilder(
        animation: widget.pulse,
        builder: (BuildContext _, Widget? _) {
          final double t = widget.pulse.value;
          final double glow = 0.40 + (t * 0.45);
          return AnimatedScale(
            scale: _down ? 0.95 : 1.0,
            duration: const Duration(milliseconds: 80),
            child: Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(
                vertical: widget.compact ? 10 : 16,
              ),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: _down
                      ? const <Color>[Color(0xFFB35900), Color(0xFF8A4100)]
                      : const <Color>[
                          Color(0xFFFFD24A),
                          Color(0xFFFF8A00),
                          Color(0xFFD64F00),
                        ],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
                borderRadius: BorderRadius.circular(38),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.92),
                  width: 3,
                ),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: const Color(0xFFFF8A00).withValues(alpha: glow),
                    blurRadius: 22 + t * 14,
                    spreadRadius: t * 3,
                  ),
                  const BoxShadow(
                    color: Color(0x55000000),
                    blurRadius: 8,
                    offset: Offset(0, 4),
                  ),
                ],
              ),
              child: Center(
                child: Text(
                  'Accept',
                  style: TextStyle(
                    color: const Color(0xFF2A1100),
                    fontSize: widget.compact ? 16 : 22,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.0,
                    shadows: const <Shadow>[
                      Shadow(
                        color: Color(0x55FFFFFF),
                        offset: Offset(0, 1),
                        blurRadius: 2,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _SkipPill extends StatefulWidget {
  final VoidCallback onTap;
  final bool compact;
  const _SkipPill({required this.onTap, this.compact = false});

  @override
  State<_SkipPill> createState() => _SkipPillState();
}

class _SkipPillState extends State<_SkipPill> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _down = true),
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) {
        setState(() => _down = false);
        widget.onTap();
      },
      child: AnimatedOpacity(
        opacity: _down ? 0.55 : 0.95,
        duration: const Duration(milliseconds: 90),
        child: Container(
          width: double.infinity,
          padding: EdgeInsets.symmetric(vertical: widget.compact ? 7 : 12),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.32),
            borderRadius: BorderRadius.circular(28),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.55),
              width: 1.4,
            ),
          ),
          child: Center(
            child: Text(
              'Skip',
              style: TextStyle(
                color: Colors.white,
                fontSize: widget.compact ? 14 : 18,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
                shadows: const <Shadow>[
                  Shadow(
                    color: Colors.black54,
                    blurRadius: 4,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
