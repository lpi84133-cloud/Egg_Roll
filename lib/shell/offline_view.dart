import 'package:flutter/material.dart';

/// Shown whenever the gray flow needs internet but doesn't have it.
///
/// Visual strategy:
///   • Full-screen orientation-aware background image from `assets/`.
///   • One large "Retry" button anchored at the bottom (positioned
///     differently for portrait vs landscape so it sits above whatever
///     decoration is at the bottom of the background art).
///   • Button rebuilds the previous route via [retryBuilder] — works for
///     both "BootGate retry" and "PortalStage retry" callers.
class OfflineView extends StatefulWidget {
  final WidgetBuilder retryBuilder;

  const OfflineView({super.key, required this.retryBuilder});

  @override
  State<OfflineView> createState() => _OfflineViewState();
}

class _OfflineViewState extends State<OfflineView>
    with SingleTickerProviderStateMixin {
  bool _retrying = false;
  late final AnimationController _press;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _press = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 140),
    );
    _scale = Tween<double>(begin: 1.0, end: 0.94).animate(
      CurvedAnimation(parent: _press, curve: Curves.easeOut),
    );
  }

  @override
  void dispose() {
    _press.dispose();
    super.dispose();
  }

  Future<void> _retry() async {
    if (_retrying) return;
    await _press.forward();
    await _press.reverse();
    setState(() => _retrying = true);
    await Future<void>.delayed(const Duration(milliseconds: 700));
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(builder: widget.retryBuilder),
    );
  }

  @override
  Widget build(BuildContext context) {
    final Size size = MediaQuery.of(context).size;
    final bool landscape =
        MediaQuery.of(context).orientation == Orientation.landscape;
    final String bg = landscape
        ? 'assets/Horizontal_Nowifi_Screen.webp'
        : 'assets/Vertical_Nowifi_Screen.webp';

    // Button width matches the sign illustration — not the full screen.
    // In landscape, the short screen dimension (height) is the reference.
    final double btnWidth =
        landscape ? size.height * 0.52 : size.width * 0.68;
    final double btnBottom =
        landscape ? size.height * 0.07 : size.height * 0.07;

    return Scaffold(
      backgroundColor: const Color(0xFF0B1320),
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          Image.asset(
            bg,
            fit: BoxFit.cover,
            width: size.width,
            height: size.height,
          ),
          // Positioned WITHOUT top/height: the widget sizes itself to its
          // child's intrinsic height (no full-screen expansion).
          // left:0 + right:0 spans full width so Center can place the
          // fixed-width button in the exact horizontal middle regardless
          // of any camera-notch inset the Scaffold body might have.
          Positioned(
            // Slight rightward nudge (landscape only) so the button sits
            // visually under the sign centre in the background art.
            left: landscape ? 5.0 : 0,
            right: landscape ? -5.0 : 0,
            bottom: btnBottom,
            child: Center(
              child: SizedBox(
                width: btnWidth,
                child: ScaleTransition(
                  scale: _scale,
                  child: _RetryButton(
                    busy: _retrying,
                    onPressed: _retry,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RetryButton extends StatelessWidget {
  final bool busy;
  final VoidCallback onPressed;

  const _RetryButton({required this.busy, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    // Egg-Roll branded gradient + warm shadow. Different colour stops
    // and stroke from the AlertPromo button so the visuals don't repeat.
    final BorderRadius radius = BorderRadius.circular(22);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: busy
            ? const LinearGradient(
                colors: <Color>[Color(0xFF4F2C00), Color(0xFF4F2C00)],
              )
            : const LinearGradient(
                colors: <Color>[
                  Color(0xFFFFE066),
                  Color(0xFFFFA552),
                  Color(0xFFE0671A),
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
        borderRadius: radius,
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.85),
          width: 2.5,
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: const Color(0xFFFF8A00).withValues(alpha: busy ? 0.0 : 0.45),
            blurRadius: 22,
            spreadRadius: 1,
            offset: const Offset(0, 8),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.32),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: radius,
        child: InkWell(
          borderRadius: radius,
          onTap: busy ? null : onPressed,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Center(
              child: busy
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: const <Widget>[
                        SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.6,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              Color(0xFFFFE066),
                            ),
                          ),
                        ),
                        SizedBox(width: 14),
                        Text(
                          'Connecting...',
                          style: TextStyle(
                            color: Color(0xFFFFE066),
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                          ),
                        ),
                      ],
                    )
                  : const Text(
                      'RETRY',
                      style: TextStyle(
                        color: Color(0xFF2A1100),
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.4,
                        shadows: <Shadow>[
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
        ),
      ),
    );
  }
}
